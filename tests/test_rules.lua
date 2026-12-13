-- Pure rules: faction map, wave decision, level rule, goons, loot roll, config checks, text helpers.
-- Needs REPRISAL_MOD (the mod folder). Run under lua5.4 and lua.
local here = debug.getinfo(1, "S").source:gsub("^@", ""):match("^(.*)/[^/]*$") or "."
package.path = here .. "/?.lua;" .. package.path
local T = require("lib")
local mod = assert(os.getenv("REPRISAL_MOD"), "REPRISAL_MOD not set")
local R = dofile(mod .. "/src/rules.lua")
local X = dofile(mod .. "/src/text.lua")
local rows = dofile(here .. "/fixtures/invader_rows.lua")
local cfgRaw = dofile(mod .. "/config.lua")

local function groupsOfDump()
  local seen, list = {}, {}
  for _, r in ipairs(rows) do if not seen[r[2]] then seen[r[2]] = true; list[#list + 1] = r[2] end end
  return list
end

T.test("P1 faction map: every group name of the real dump", function()
  local groups = groupsOfDump()
  T.eq(#groups, 76, "the dump has 76 groups")
  local npc, monster = 0, 0
  local known = { Believer = true, FireCult = true, Hunter = true, Labman = true, Ninja = true, Sorajima = true, Viking = true, Police = true }
  for _, g in ipairs(groups) do
    local f, extra = R.parseGroup(g)
    if g:find("^Invader_Group_Monster_") then
      monster = monster + 1
      T.eq(f, nil, g .. " is a monster group")
      T.eq(extra, "monster")
    else
      npc = npc + 1
      T.truthy(f and known[f], g .. " gives a known faction, got " .. tostring(f))
    end
  end
  T.eq(npc, 36, "36 human faction groups")
  T.eq(monster, 40, "40 monster groups")
end)

T.test("P1 raid grade: a faction's group and a raid of Pals have one, the Police and a non-group none", function()
  T.eq(R.raidGrade("Invader_Group_NPC_Grade3_Ninja"), 3)
  T.eq(R.raidGrade("Invader_Group_Monster_Grade4_Sakurajima"), 4, "a raid of Pals has a grade too")
  T.eq(R.raidGrade("Invader_Group_NPC_Police"), nil)
  T.eq(R.raidGrade("None"), nil); T.eq(R.raidGrade(nil), nil)
end)

T.test("P1 faction map: the graded and the plain form", function()
  local f, g = R.parseGroup("Invader_Group_NPC_Grade3_Ninja")
  T.eq(f, "Ninja"); T.eq(g, 3)
  f, g = R.parseGroup("Invader_Group_NPC_Police")
  T.eq(f, "Police"); T.eq(g, nil)
  T.eq((R.parseGroup("Invader_Group_Monster_Grade2_Basic")), nil)
  T.eq((R.parseGroup("Invader_Group_NPC_Grade3")), nil, "a grade with no faction is no faction")
  T.eq((R.parseGroup(nil)), nil)
  T.eq((R.parseGroup("None")), nil)
  local _, why = R.parseGroup("Invader_Group_Monster_Grade1_Desert")
  T.eq(why, "monster")
end)

T.test("P1 every configured faction exists in the dump, all seven are on, Sorajima and the new bosses stay unmapped", function()
  local factions = {}
  for _, g in ipairs(groupsOfDump()) do local f = R.parseGroup(g); if f then factions[f] = true end end
  for f, id in pairs(cfgRaw.bosses) do
    T.truthy(factions[f], "faction " .. f .. " is a faction of the dump")
    T.truthy(id:match("^GYM_"), id)
  end
  T.eq(cfgRaw.bosses.Sorajima, nil, "Sorajima is unmapped")
  for _, id in pairs(cfgRaw.bosses) do
    T.truthy(id ~= "GYM_BlueSkyDragon" and id ~= "GYM_WorldTreeDragon", "the 1.0 bosses are unmapped")
  end
  local n = 0
  for _ in pairs(cfgRaw.bosses) do n = n + 1 end
  T.eq(n, 7, "all seven bosses are on (PK, 2026-11-28)")
  local want = { Ninja = "GYM_MoonQueen", Hunter = "GYM_ElecPanda", Believer = "GYM_LilyQueen", FireCult = "GYM_ThunderDragonMan",
    Police = "GYM_Horus", Labman = "GYM_BlackGriffon", Viking = "GYM_SnowTigerBeastman" }
  for f, id in pairs(want) do T.eq(cfgRaw.bosses[f], id, f .. " is mapped to its boss") end
end)

T.test("P1 the seven boss lines in config.lua are live lines, none commented out", function()
  local f = assert(io.open(mod .. "/config.lua", "r")); local text = f:read("a"); f:close()
  for _, pair in ipairs({ { "Ninja", "GYM_MoonQueen" }, { "Hunter", "GYM_ElecPanda" }, { "Believer", "GYM_LilyQueen" },
      { "FireCult", "GYM_ThunderDragonMan" }, { "Police", "GYM_Horus" }, { "Labman", "GYM_BlackGriffon" }, { "Viking", "GYM_SnowTigerBeastman" } }) do
    T.truthy(text:find("\n    " .. pair[1] .. "%s+= \"" .. pair[2] .. "\","), pair[1] .. " is a live line")
    T.falsy(text:find("\n%s*%-%-%s+" .. pair[1] .. "%s+= \""), pair[1] .. " is not listed as a comment")
  end
end)

T.test("P1 boss ids: a missing one is dropped with a note", function()
  local map, notes = R.checkBosses({ Ninja = "GYM_MoonQueen", Hunter = "GYM_Nope", Viking = "bad id" }, function(id) return id == "GYM_MoonQueen" end)
  T.eq(map.Ninja, "GYM_MoonQueen"); T.eq(map.Hunter, nil); T.eq(map.Viking, nil)
  T.eq(#notes, 2)
  T.contains(table.concat(notes, "|"), "GYM_Nope")
  local m2, n2 = R.checkBosses({ Ninja = "GYM_MoonQueen" }, function() return nil end)
  T.eq(next(m2), nil, "an unreadable table keeps nothing")
  T.eq(#n2, 1)
end)

T.test("P3 wave counts: highest Wave of each group in the dump", function()
  local list = {}
  for _, r in ipairs(rows) do list[#list + 1] = { group = r[2], wave = r[3] } end
  local totals = R.waveTotals(list)
  T.eq(totals["Invader_Group_NPC_Grade1_Hunter"], 1)
  T.eq(totals["Invader_Group_NPC_Grade3_Ninja"], 3)
  T.eq(totals["Invader_Group_NPC_Police"], 3)
  T.eq(totals["Invader_Group_Monster_Grade5_Basic"], 5)
  local dist = {}
  for _, n in pairs(totals) do dist[n] = (dist[n] or 0) + 1 end
  T.eq(dist[1], 15); T.eq(dist[2], 15); T.eq(dist[3], 30); T.eq(dist[4], 8); T.eq(dist[5], 8)
  T.eq(R.waveTotals({ { group = "g", wave = 2.0 }, { group = "g", wave = 1 }, { group = 7, wave = 3 }, { group = "h", wave = "x" } }).g, 2, "a float wave counts")
end)

-- The tracker counts the waves; whether the raid is a boss raid is decided apart (boss.lua decide). Here the decision is played
-- by setting rec.decided, as decide does when the roll says boss (over.hit = false: the roll said no).
local function step(tr, key, over)
  local ctx = { row = "139", now = 1000, resetAfter = 1800, total = 3 }
  for k, v in pairs(over or {}) do ctx[k] = v end
  if over and over.total == false then ctx.total = nil end
  local rec, restart = tr:step(key, ctx)
  if rec.decided == nil then rec.decided = (over and over.hit == false) and "miss" or "hit" end
  local action = R.takeBossTurn(rec) and "boss" or "count"
  return rec, action, restart
end

T.test("P3 last wave: the boss only at wave 3 of 3", function()
  local tr = R.newTracker()
  local _, a1 = step(tr, "a"); local _, a2 = step(tr, "a"); local rec, a3 = step(tr, "a")
  T.eq(a1, "count"); T.eq(a2, "count"); T.eq(a3, "boss"); T.eq(rec.wave, 3)
  local _, a4 = step(tr, "a")
  T.eq(a4, "count", "a fourth fire never gives a second boss")
  local _, a5 = step(tr, "a", { total = 3 })
  T.eq(a5, "count")
end)

T.test("P3 last wave: a one-wave group gets its boss at wave 1", function()
  local tr = R.newTracker()
  local rec, a = step(tr, "x", { total = 1 })
  T.eq(a, "boss"); T.eq(rec.wave, 1)
  local _, b = step(tr, "x", { total = 1 })
  T.eq(b, "count")
end)

T.test("P3 last wave: unknown total gives no boss, the count goes on", function()
  local tr = R.newTracker()
  local rec, a = step(tr, "x", { total = false }); T.eq(a, "count"); T.eq(rec.wave, 1)
  local rec2, b = step(tr, "x", { total = 2 }); T.eq(b, "boss"); T.eq(rec2.wave, 2)
end)

T.test("P3 never twice: placed is set before the caller writes", function()
  local tr = R.newTracker()
  step(tr, "a", { total = 2 })
  local rec, act = step(tr, "a", { total = 2 })
  T.eq(act, "boss"); T.truthy(rec.placed)
  T.truthy(rec.placedWaves and rec.placedWaves[2], "the wave is marked before the write")
  T.falsy(R.takeBossTurn(rec), "a second fire of the boss wave takes no second turn")
end)

T.test("P3 a new raid on the same key: other row, or idle too long", function()
  local tr = R.newTracker()
  step(tr, "a"); step(tr, "a")
  local rec = step(tr, "a", { row = "140" })
  T.eq(rec.wave, 1, "another chosen row is another raid")
  step(tr, "a", { row = "140", now = 1010 })
  local rec2 = step(tr, "a", { row = "140", now = 1010 + 1801 })
  T.eq(rec2.wave, 1, "idle past the limit starts again")
  local rec3 = step(tr, "a", { row = "140", now = 1010 + 1801 + 1800 })
  T.eq(rec3.wave, 2, "exactly at the limit does not")
end)

T.test("R1 a first wave under an existing key is a new raid, whatever the row and the clock say", function()
  local tr = R.newTracker()
  step(tr, "a"); step(tr, "a")                              -- wave 2 of 3: its bodies are gone, the list is empty: still the same raid
  local mid, _, midWhy = step(tr, "a", { fresh = true, now = 1003 })
  T.eq(mid.wave, 3, "an empty list at a middle wave is the same raid"); T.eq(midWhy, nil)
  local rec, act, why = step(tr, "a", { fresh = true, now = 1005 })   -- the raid's last wave is played: now a first wave is a new raid
  T.eq(rec.wave, 1, "same key, same row, 5 s later: still a new raid"); T.eq(why, "first wave"); T.eq(act, "count")
  local r2, a2, w2 = step(tr, "a", { fresh = false, now = 1010 })
  T.eq(r2.wave, 2); T.eq(w2, nil, "a later wave (fresh = false) restarts nothing")
  local r3, _, w3 = step(tr, "a", { now = 1015 })
  T.eq(r3.wave, 3); T.eq(w3, nil, "an unknown first-wave sign (nil) restarts nothing")
  -- the full raid, then a first wave on the same key inside 1800 s: the new raid gets its own boss
  local tr2 = R.newTracker()
  local acts = {}
  for i = 1, 3 do local _, a = step(tr2, "k", { now = 1000 + i }); acts[#acts + 1] = a end
  T.eq(acts[3], "boss")
  acts = {}
  for i = 1, 3 do local _, a = step(tr2, "k", { now = 1100 + i, fresh = (i == 1) }); acts[#acts + 1] = a end
  T.eq(table.concat(acts, ","), "count,count,boss", "raid 2 wave 3 of 3 holds its boss")
  local un = R.newTracker()
  step(un, "u", { total = false }); local _, _, whyU = step(un, "u", { total = false, fresh = true })
  T.eq(whyU, "first wave", "a group whose size is unknown: the sign alone decides")
  local _, _, why4 = step(tr2, "z", { fresh = true })
  T.eq(why4, nil, "a first wave with no record before it restarts nothing")
end)

T.test("R1 the restart reasons: other row, idle", function()
  local tr = R.newTracker()
  step(tr, "a")
  local _, _, w1 = step(tr, "a", { row = "140" })
  T.eq(w1, "other row")
  local _, _, w2 = step(tr, "a", { row = "140", now = 1000 + 1801 })
  T.eq(w2, "idle")
end)

T.test("P3 the tracker prunes its oldest record", function()
  local tr = R.newTracker(3)
  for i = 1, 5 do step(tr, "k" .. i, { now = 1000 + i }) end
  T.eq(tr:count(), 3)
  T.eq(tr:get("k1"), nil); T.truthy(tr:get("k5"))
end)

T.test("P3 the tracker never prunes the record it has just made, even when every record carries the same second", function()
  local tr = R.newTracker(3)
  for i = 1, 200 do
    local rec = step(tr, "k" .. i, { now = 1000 })
    T.truthy(tr:get("k" .. i) == rec, "raid " .. i .. " kept its own record")
  end
  T.eq(tr:count(), 3)
  local tr2 = R.newTracker(3)
  for i = 1, 200 do
    local rec = tr2:early("e" .. i, { now = 1000 })
    T.truthy(tr2:get("e" .. i) == rec, "announced raid " .. i .. " kept its own record")
  end
  T.eq(tr2:count(), 3)
end)

T.test("P4 level rule: PK's example, average 43 in a level-22 base gives 52", function()
  local pals = {}
  for i = 1, 10 do pals[i] = 43 end
  local lv, d = R.bossLevel({ players = { 43 }, pals = pals, baseLevel = 22, minLevel = 20, maxLevel = 65 })
  T.eq(lv, 52)
  T.eq(d.players, 1); T.eq(d.pals, 10)
  T.eq(math.type(lv), "integer")
end)

T.test("P4 level rule: one pooled average, only the 10 strongest Pals", function()
  local pals = {}
  for i = 1, 12 do pals[i] = 40 + i end   -- 41..52: the top 10 are 43..52
  local lv, d = R.bossLevel({ players = { 50, 30 }, pals = pals, baseLevel = 0, minLevel = 1, maxLevel = 99 })
  T.eq(d.pals, 10)
  local sum = 50 + 30
  for l = 43, 52 do sum = sum + l end
  T.eq(lv, math.floor(sum / 12 + 0.5))
end)

T.test("P4 level rule: edge cases", function()
  T.eq((R.bossLevel({ players = { 40 }, pals = {}, baseLevel = 10, minLevel = 20, maxLevel = 65 })), 44, "no Pal: the player alone")
  T.eq((R.bossLevel({ players = {}, pals = { 40, 50 }, baseLevel = 0, minLevel = 20, maxLevel = 65 })), 45, "no player: the Pals alone")
  local lv, why = R.bossLevel({ players = {}, pals = {}, baseLevel = 22, minLevel = 20, maxLevel = 65 })
  T.eq(lv, nil); T.contains(why, "no player level")
  T.eq((R.bossLevel({ players = { 5 }, pals = { 5 }, baseLevel = 1, minLevel = 20, maxLevel = 65 })), 20, "clamped up to the minimum")
  local lv2, d2 = R.bossLevel({ players = { 60 }, pals = { 60 }, baseLevel = 35, minLevel = 20, maxLevel = 65 })
  T.eq(lv2, 65); T.eq(d2.clamped, "max")
  T.eq((R.bossLevel({ players = { 10 }, pals = {}, baseLevel = 5, minLevel = 1, maxLevel = 65 })), 11, "10.5 rounds to 11")
  T.eq((R.bossLevel({ players = { 10 }, pals = {}, baseLevel = nil, minLevel = 1, maxLevel = 65 })), 10, "no base level: no percentage")
  T.eq((R.bossLevel({ players = { 0, "x", -3, 40 }, pals = { false }, baseLevel = 0, minLevel = 1, maxLevel = 65 })), 40, "unreadable levels are ignored")
end)

T.test("PB the sample: floor of the share, at least one Pal, strongest first", function()
  local list = {}
  for i = 1, 45 do list[i] = i end
  local top = R.palSample(list, 33)
  T.eq(#top, 14, "floor(45 * 33 / 100)"); T.eq(top[1], 45); T.eq(top[14], 32)
  T.eq(#R.palSample(list, 100), 45); T.eq(#R.palSample(list, 1), 1, "0.45 rounds up to the minimum of 1")
  T.eq(#R.palSample({ 70, 5, 5 }, 33), 1, "min 1 Pal"); T.eq(R.palSample({ 70, 5, 5 }, 33)[1], 70)
  T.eq(#R.palSample({}, 33), 0, "no Pal, no sample")
  T.eq(#R.palSample({ 40, "x", false, 0 }, 100), 1, "unreadable levels are left out")
  T.eq(R.PALBOX_SLOTS, 960)
end)

T.test("PB level rule: palShare picks the third, without it the 10 strongest", function()
  local pals = {}
  for i = 1, 12 do pals[i] = 50 end
  for i = 1, 33 do pals[#pals + 1] = 10 end
  local lv, d = R.bossLevel({ players = { 40, 60 }, pals = pals, palShare = 33, baseLevel = 0, minLevel = 1, maxLevel = 99 })
  T.eq(d.pals, 14); T.eq(#d.palTop, 14); T.eq(lv, 45)
  local lv10, d10 = R.bossLevel({ players = { 40, 60 }, pals = pals, baseLevel = 0, minLevel = 1, maxLevel = 99 })
  T.eq(d10.pals, 10, "no share: the base-worker rule"); T.eq(lv10, 50)
end)

T.test("PB config: palShare is a whole number from 1 to 100, default 33", function()
  local c, notes = R.checkConfig({})
  T.eq(c.palShare, 33); T.eq(#notes, 0)
  T.eq(R.checkConfig({ palShare = 1 }).palShare, 1); T.eq(R.checkConfig({ palShare = 100 }).palShare, 100)
  T.eq(R.checkConfig({ palShare = 50.9 }).palShare, 50, "rounded down to a whole number")
  local low, n1 = R.checkConfig({ palShare = 0 }); T.eq(low.palShare, 33); T.contains(n1[1], "palShare must be a number from 1 to 100")
  T.eq(R.checkConfig({ palShare = 101 }).palShare, 33); T.eq(R.checkConfig({ palShare = "33" }).palShare, 33)
  T.eq(R.checkConfig({ palShare = 0 / 0 }).palShare, 33)
  T.eq(cfgRaw.palShare, 33, "the shipped config line")
end)

T.test("P4 ceiling: the game's cap, the config value, the fallback", function()
  local cfg = { maxLevel = 0, fallbackMaxLevel = 65 }
  local c, from = R.ceiling(cfg, 70); T.eq(c, 70); T.contains(from, "game cap")
  c, from = R.ceiling(cfg, nil); T.eq(c, 65); T.contains(from, "fallback")
  c = R.ceiling({ maxLevel = 50, fallbackMaxLevel = 65 }, 70); T.eq(c, 50)
  c = R.ceiling({ maxLevel = 50, fallbackMaxLevel = 65 }, nil); T.eq(c, 50)
end)

T.test("R2 ceiling: maxLevel is honoured as it is, above the game's cap too", function()
  local c, from = R.ceiling({ maxLevel = 100, fallbackMaxLevel = 65 }, 80)
  T.eq(c, 100, "100 over a cap of 80"); T.eq(from, "config.maxLevel")
  T.eq((R.ceiling({ maxLevel = 80, fallbackMaxLevel = 65 }, 70)), 80, "80 over a cap of 70")
  T.eq((R.ceiling({ maxLevel = 100, fallbackMaxLevel = 65 }, nil)), 100)
  T.eq((R.ceiling({ maxLevel = 0, fallbackMaxLevel = 65 }, 80)), 80, "0 still means the game's cap")
  local lv = R.bossLevel({ players = { 90 }, pals = { 90 }, baseLevel = 22, minLevel = 20, maxLevel = 100 })
  T.eq(lv, 100, "the level may reach brackets 90 and 100")
end)

T.test("P5 goons: raised to the target, never lowered, slot 1 left alone", function()
  local plan = R.goonRaises({ [1] = 10, [2] = 20, [3] = 45, [4] = 37, [5] = nil }, 5, 37)
  T.eq(#plan, 1); T.eq(plan[1].slot, 2); T.eq(plan[1].to, 37); T.eq(plan[1].from, 20)
  T.eq(#R.goonRaises({ 1, 50, 60 }, 3, 40), 0, "all above: nothing")
  T.eq(#R.goonRaises({ 1 }, 1, 40), 0, "a one-member wave has no goon")
end)

-- ================================================================ A2 the loot table (loot.lua)

local lootRaw = dofile(mod .. "/loot.lua")
local function allExist() return true end

-- The brief's table, typed again here (SPEC-2.md, A2), so that loot.lua is checked against the brief and not against itself.
local GOLD = { [20] = { 500, 1800 }, [30] = { 1200, 3600 }, [40] = { 2400, 6000 }, [50] = { 4400, 10000 }, [60] = { 7600, 16000 },
  [70] = { 12000, 24000 }, [80] = { 18000, 36000 }, [90] = { 28000, 56000 }, [100] = { 42000, 84000 } }
local DOGS = { [20] = { 30, 50 }, [30] = { 50, 90 }, [40] = { 80, 140 }, [50] = { 120, 200 }, [60] = { 160, 280 },
  [70] = { 250, 400 }, [80] = { 350, 550 }, [90] = { 450, 700 }, [100] = { 600, 900 } }
local SPHERES = {
  [20] = { { "PalSphere", 5, 10 }, { "PalSphere_Mega", 3, 7 } }, [30] = { { "PalSphere_Mega", 4, 8 }, { "PalSphere_Giga", 3, 6 } },
  [40] = { { "PalSphere_Tera", 4, 8 } }, [50] = { { "PalSphere_Tera", 5, 10 }, { "PalSphere_Master", 4, 8 } },
  [60] = { { "PalSphere_Master", 5, 10 }, { "PalSphere_Legend", 4, 8 } }, [70] = { { "PalSphere_Legend", 5, 10 }, { "PalSphere_Ultimate", 4, 8 } },
  [80] = { { "PalSphere_Ultimate", 5, 10 }, { "PalSphere_Exotic", 4, 8 } }, [90] = { { "PalSphere_Ancient_1", 10, 20 } },
  [100] = { { "PalSphere_Ancient_2", 5, 10 } } }
local SOULS = {
  [20] = { { "PalUpgradeStone", 3, 5 } }, [30] = { { "PalUpgradeStone", 5, 7 }, { "PalUpgradeStone2", 3, 5 } },
  [40] = { { "PalUpgradeStone2", 5, 7 }, { "PalUpgradeStone3", 3, 5 } }, [50] = { { "PalUpgradeStone2", 5, 7 }, { "PalUpgradeStone3", 3, 5 } },
  [60] = { { "PalUpgradeStone3", 5, 7 } }, [70] = { { "PalUpgradeStone3", 5, 7 }, { "PalUpgradeStone4", 3, 6 } },
  [80] = { { "PalUpgradeStone4", 4, 8 } }, [90] = { { "PalUpgradeStone4", 4, 8 } }, [100] = { { "PalUpgradeStone4", 8, 12 } } }
-- the work book chances, doubled by PK on 2026-12-06 (were 0.20 at 20 to 0.40 at 100)
local BOOK = { [20] = 0.40, [30] = 0.46, [40] = 0.50, [50] = 0.56, [60] = 0.60, [70] = 0.66, [80] = 0.70, [90] = 0.76, [100] = 0.80 }
local CARD = { [40] = { 1, 0.40 }, [50] = { 1, 0.40 }, [60] = { 2, 0.30 }, [70] = { 2, 0.30 }, [80] = { 3, 0.20 }, [90] = { 3, 0.20 }, [100] = { 3, 0.20 } }
-- the Training Crystal (PK 2026-11-29, "alright yes"): 1, at 10% at 50, 20% at 60, every time from 70, as a hard tower does
local LVUP = { [50] = 0.10, [60] = 0.20, [70] = 1.0, [80] = 1.0, [90] = 1.0, [100] = 1.0 }
local RANK = { [70] = 0.01, [80] = 0.02, [90] = 0.03, [100] = 0.03 }
local BOSSES = {
  GYM_ElecPanda = { { "LineThunder", "ThreeThunder", "LightningStrike" }, { "Transport", "GenerateElectricity" } },
  GYM_LilyQueen = { { "GrassTornado", "RootAttack", "SolarBeam" }, { "Seeding", "ProductMedicine" } },
  GYM_ThunderDragonMan = { { "SpreadPulse", "Thunderbolt", "DragonBreath" }, { "GenerateElectricity", "Transport" } },
  GYM_Horus = { { "FlareArrow", "Inferno", "FireBall" }, { "EmitFlame", "Transport" } },
  GYM_BlackGriffon = { { "ShadowBall", "GhostFlame", "DarkLaser" }, { "Collection" } },
  GYM_MoonQueen = { { "AirBlade", "PowerBall", "BlastCanon" }, { "Handcraft", "ProductMedicine" } },
  GYM_SnowTigerBeastman = { { "IcicleThrow", "FrostBreath", "BlizzardLance" }, { "Mining", "Deforest" } },
}
-- Each boss's own Lotus (L): the one its hard tower gives in the game (BP_PalBossBattleManager 1.0.5, SuccessItemList); Saya and
-- Bjorn give any of the five. One roll per kill, 5% at bracket 20 rising to 20% at 100 (PK: "at 5% ... raise ... towards higher level").
local FIVE_LOTUS = { "Lotus_hp_02", "Lotus_stamina_02", "Lotus_attack_02", "Lotus_workspeed_02", "Lotus_weight_02" }
local LOTUS = {
  GYM_ElecPanda = { "Lotus_workspeed_02" }, GYM_LilyQueen = { "Lotus_hp_02" }, GYM_ThunderDragonMan = { "Lotus_stamina_02" },
  GYM_Horus = { "Lotus_weight_02" }, GYM_BlackGriffon = { "Lotus_attack_02" }, GYM_MoonQueen = FIVE_LOTUS, GYM_SnowTigerBeastman = FIVE_LOTUS,
}
local LOTUS_CHANCE = { [20] = 0.05, [30] = 0.07, [40] = 0.09, [50] = 0.11, [60] = 0.13, [70] = 0.14, [80] = 0.16, [90] = 0.18, [100] = 0.20 }
local function xpItem(b) return b <= 40 and "ExpBoost_03" or "ExpBoost_04" end
local function sorted(t) local l = {}; for k in pairs(t) do l[#l + 1] = k end; table.sort(l); return l end

-- the sure lines of a bracket, in table order: gold, Dog Coins, the XP item, the spheres
local function sureLines(b)
  local l = { { "Money", GOLD[b][1], GOLD[b][2] }, { "DogCoin", DOGS[b][1], DOGS[b][2] }, { xpItem(b), 20, 40 } }   -- 20-40 manuals (PK 2026-11-29)
  for _, sp in ipairs(SPHERES[b]) do l[#l + 1] = sp end
  return l
end

local function roll(plan, boss, b, v) return R.rollBracket(plan, boss, b, function() return v end) end
local function asText(rolled) local t = {}; for _, r in ipairs(rolled) do t[#t + 1] = r.item .. " x" .. r.count end; return table.concat(t, ", ") end

for _, b in ipairs(sorted(GOLD)) do
  T.test("A2 bracket " .. b .. ": every loot line against the brief", function()
    local plan, notes = R.checkLootTable(lootRaw, allExist)
    T.eq(#notes, 0, "loot.lua is clean: " .. table.concat(notes, "; "))
    local br = plan.brackets[b]
    T.truthy(br, "bracket " .. b .. " exists")
    -- the table itself
    local sure = sureLines(b)
    T.eq(#br.always, #sure, "sure lines")
    for i, l in ipairs(sure) do
      T.eq(br.always[i].item, l[1], "sure line " .. i); T.eq(br.always[i].min, l[2], l[1] .. " min"); T.eq(br.always[i].max, l[3], l[1] .. " max")
      T.eq(br.always[i].chance, 1.0, l[1] .. " is always given")
    end
    T.eq(#br.soul, #SOULS[b], "Pal Soul options")
    for i, l in ipairs(SOULS[b]) do T.eq(br.soul[i].item, l[1]); T.eq(br.soul[i].min, l[2]); T.eq(br.soul[i].max, l[3]) end
    local extras = {}
    if LVUP[b] then extras[#extras + 1] = { "LvUP_01", 1, 1, LVUP[b] } end
    if RANK[b] then extras[#extras + 1] = { "Rankup_Arbitrary", 1, 1, RANK[b] } end
    T.eq(#br.extra, #extras, "extra lines")
    for i, l in ipairs(extras) do T.eq(br.extra[i].item, l[1]); T.eq(br.extra[i].min, l[2]); T.eq(br.extra[i].max, l[3]); T.eq(br.extra[i].chance, l[4], l[1] .. " chance") end
    T.eq(br.book, BOOK[b], "work book chance")
    T.eq(br.lotus, LOTUS_CHANCE[b], "Lotus chance")
    if CARD[b] then T.eq(br.card.n, CARD[b][1], "card number"); T.eq(br.card.chance, CARD[b][2], "card chance") else T.eq(br.card, nil, "no card") end
    -- the lines as rolled, for every boss: the lowest roll hits every chance, the highest misses every chance
    for _, boss in ipairs(sorted(BOSSES)) do
      local cards, books = BOSSES[boss][1], BOSSES[boss][2]
      local want = {}
      for _, l in ipairs(sure) do want[#want + 1] = l[1] .. " x" .. l[2] end
      want[#want + 1] = SOULS[b][1][1] .. " x" .. SOULS[b][1][2]
      for _, l in ipairs(extras) do want[#want + 1] = l[1] .. " x" .. l[2] end
      want[#want + 1] = "WorkSuitability_AddTicket_" .. books[1] .. " x1"
      if CARD[b] then want[#want + 1] = "SkillCard_" .. cards[CARD[b][1]] .. " x1" end
      want[#want + 1] = LOTUS[boss][1] .. " x1"
      T.eq(asText(roll(plan, boss, b, 0)), table.concat(want, ", "), boss .. " lowest roll")
      local top = {}
      for _, l in ipairs(sure) do top[#top + 1] = l[1] .. " x" .. l[3] end
      local lastSoul = SOULS[b][#SOULS[b]]
      top[#top + 1] = lastSoul[1] .. " x" .. lastSoul[3]
      if LVUP[b] == 1.0 then top[#top + 1] = "LvUP_01 x1" end   -- a sure Training Crystal from 70: the highest draw cannot miss it
      T.eq(asText(roll(plan, boss, b, 0.9999999)), table.concat(top, ", "), boss .. " highest roll")
    end
  end)
end

T.test("A2 the table holds exactly the 9 brackets, 20 to 100, and the 7 bosses, each with 3 cards and 1 or 2 books", function()
  local plan, notes = R.checkLootTable(lootRaw, allExist)
  T.eq(#notes, 0)
  local n = 0
  for b in pairs(plan.brackets) do n = n + 1; T.truthy(GOLD[b], "bracket " .. tostring(b) .. " is one of the brief's") end
  T.eq(n, 9)
  local nb = 0
  for id, e in pairs(plan.bosses) do
    nb = nb + 1
    T.truthy(BOSSES[id], id .. " is one of the brief's")
    for i = 1, 3 do T.eq(e.cards[i], "SkillCard_" .. BOSSES[id][1][i], id .. " card " .. i) end
    T.eq(#e.books, #BOSSES[id][2], id .. " books")
    for i, name in ipairs(BOSSES[id][2]) do T.eq(e.books[i], "WorkSuitability_AddTicket_" .. name, id .. " book " .. i) end
    T.eq(#e.lotus, #LOTUS[id], id .. " Lotus kinds")
    for i, item in ipairs(LOTUS[id]) do T.eq(e.lotus[i], item, id .. " Lotus " .. i) end
  end
  T.eq(nb, 7)
  T.eq(#plan.bosses.GYM_BlackGriffon.books, 1, "Victor has one book")
end)

T.test("L1 the Lotus: one roll per kill on the bracket's chance, after the card; a hit picks one kind; a bad id drops that kind only", function()
  local raw = { brackets = { [20] = { always = { { item = "Money", min = 1, max = 1 } }, lotus = 0.05 }, [100] = { always = { { item = "Money", min = 1, max = 1 } }, lotus = 0.20 },
      [50] = { always = { { item = "Money", min = 1, max = 1 } } } },
    bosses = { GYM_X = { cards = { "A", "B", "C" }, books = { "W" }, lotus = { "Lotus_a", "Nope", "Lotus_b" } }, GYM_Y = { cards = { "A", "B", "C" }, books = { "W" }, lotus = { "Lotus_c" } } } }
  local plan, notes = R.checkLootTable(raw, function(id) return id ~= "Nope" end)
  T.eq(#plan.bosses.GYM_X.lotus, 2, "the unknown kind is dropped, the two others kept")
  T.contains(table.concat(notes, "; "), "loot boss GYM_X lotus 2 dropped: item Nope is not a row of the item table")
  local function draws(list) local i = 0; return function() i = i + 1; return list[i] or 0.99 end, function() return i end end
  local rng, n = draws({ 0.04, 0.0 })
  T.eq(asText(R.rollBracket(plan, "GYM_X", 20, rng)), "Money x1, Lotus_a x1", "0.04 hits 5%, the pick 0 gives the first kind")
  T.eq(n(), 2, "a hit with two kinds: one hit draw and one pick draw")
  rng, n = draws({ 0.04, 0.99 })
  T.eq(asText(R.rollBracket(plan, "GYM_X", 20, rng)), "Money x1, Lotus_b x1", "the pick 0.99 gives the last kind")
  rng, n = draws({ 0.06 })
  T.eq(asText(R.rollBracket(plan, "GYM_X", 20, rng)), "Money x1", "0.06 misses 5%")
  T.eq(n(), 1, "a miss draws once")
  T.eq(asText(R.rollBracket(plan, "GYM_X", 100, function() return 0.19 end)), "Money x1, Lotus_a x1", "0.19 hits 20% at bracket 100 (and its pick 0.19 gives the first kind)")
  rng, n = draws({ 0.01 })
  T.eq(asText(R.rollBracket(plan, "GYM_Y", 20, rng)), "Money x1, Lotus_c x1", "one kind: no pick draw")
  T.eq(n(), 1)
  T.eq(asText(R.rollBracket(plan, "GYM_X", 50, function() return 0 end)), "Money x1", "a bracket with no Lotus chance gives none")
  T.eq(asText(R.rollBracket(plan, "GYM_Other", 20, function() return 0 end)), "Money x1", "a boss the table does not know has no Lotus")
end)

T.test("A2 bracket of a level: the tens, 20 at the bottom, 100 at the top", function()
  for _, c in ipairs({ { 1, 20 }, { 19, 20 }, { 20, 20 }, { 29, 20 }, { 30, 30 }, { 39, 30 }, { 52, 50 }, { 79, 70 }, { 80, 80 }, { 99, 90 }, { 100, 100 }, { 105, 100 }, { 400, 100 } }) do
    T.eq(R.bracketOf(c[1]), c[2], "level " .. c[1])
  end
end)

T.test("A2 the one-of line: one option, at equal odds, then its own count", function()
  local plan = R.checkLootTable(lootRaw, allExist)
  -- bracket 30: 5-7 PalUpgradeStone or 3-5 PalUpgradeStone2; the pick draw comes first, the count draw next
  local function soul(draws)
    local i = 0
    local out = R.rollBracket(plan, "GYM_MoonQueen", 30, function() i = i + 1; return draws[i] or 0.9999999 end)
    for _, r in ipairs(out) do if r.item:find("^PalUpgradeStone") then return r end end
  end
  -- the sure lines with a range draw first, then the pick, then the count
  local sure = 0
  for _, l in ipairs(plan.brackets[30].always) do if l.max > l.min then sure = sure + 1 end end
  local function draws(pick, count)
    local d = {}
    for i = 1, sure do d[i] = 0 end
    d[sure + 1], d[sure + 2] = pick, count
    return d
  end
  local a, b = soul(draws(0.0, 0.0)), soul(draws(0.49, 0.9999999))
  T.eq(a.item, "PalUpgradeStone"); T.eq(a.count, 5)
  T.eq(b.item, "PalUpgradeStone"); T.eq(b.count, 7)
  local c, d = soul(draws(0.5, 0.0)), soul(draws(0.9999999, 0.9999999))
  T.eq(c.item, "PalUpgradeStone2"); T.eq(c.count, 3)
  T.eq(d.item, "PalUpgradeStone2"); T.eq(d.count, 5)
  -- a one-option line draws only its count
  local n20 = 0
  R.rollBracket(plan, "GYM_MoonQueen", 20, function() n20 = n20 + 1; return 0.9999999 end)
  local varying = 0
  local br = plan.brackets[20]
  for _, l in ipairs(br.always) do if l.max > l.min then varying = varying + 1 end end
  T.eq(n20, varying + 1 + 1 + 1, "bracket 20: the varying sure lines, the Soul count, the book hit, the Lotus hit")
end)

T.test("A2 the work book: one roll per kill, a hit gives one book, a boss with one book gives that one", function()
  local plan = R.checkLootTable(lootRaw, allExist)
  -- bracket 20 has no extra line and no card: after the sure lines and the Soul come the book's draws, then the Lotus hit draw
  -- (made to miss here: every draw after the book's is 0.9999999)
  local base = 0
  for _, l in ipairs(plan.brackets[20].always) do if l.max > l.min then base = base + 1 end end
  base = base + 1   -- the Soul's count (one option: no pick)
  local function run(boss, hitDraw, pickDraw)
    local i, books = 0, 0
    local seq = {}
    local out = R.rollBracket(plan, boss, 20, function()
      i = i + 1
      if i == base + 1 then return hitDraw end
      if i == base + 2 then return pickDraw end
      if i > base + 2 then return 0.9999999 end
      return 0
    end)
    for _, r in ipairs(out) do if r.item:find("^WorkSuitability_AddTicket_") then books = books + 1; seq[#seq + 1] = r end end
    return i, books, seq[1]
  end
  local n, books, b = run("GYM_MoonQueen", 0.39, 0)
  T.eq(books, 1); T.eq(b.item, "WorkSuitability_AddTicket_Handcraft"); T.eq(b.count, 1); T.eq(n, base + 3, "hit draw and pick draw, then the Lotus hit draw")
  n, books, b = run("GYM_MoonQueen", 0.39, 0.5)
  T.eq(b.item, "WorkSuitability_AddTicket_ProductMedicine", "the second book at equal odds")
  n, books = run("GYM_MoonQueen", 0.40, 0.9999999)
  T.eq(books, 0, "0.40 is not below 0.40: a miss"); T.eq(n, base + 2, "a miss draws once, never twice (then the Lotus hit draw)")
  n, books, b = run("GYM_BlackGriffon", 0.39, 0.9999999)
  T.eq(books, 1); T.eq(b.item, "WorkSuitability_AddTicket_Collection"); T.eq(n, base + 2, "one book: no pick draw, the same chance (then the Lotus hit draw)")
  n, books = run("GYM_BlackGriffon", 0.40, 0)
  T.eq(books, 0)
  -- never two books in one kill, in any bracket, whatever the draws
  for _, bracket in ipairs(sorted(GOLD)) do
    local out = roll(plan, "GYM_MoonQueen", bracket, 0)
    local c = 0
    for _, r in ipairs(out) do if r.item:find("^WorkSuitability_AddTicket_") then c = c + 1 end end
    T.eq(c, 1, "bracket " .. bracket .. ": one book at most")
  end
  -- an unknown boss has no book and no card
  local none = roll(plan, "GYM_Nobody", 50, 0)
  for _, r in ipairs(none) do T.falsy(r.item:find("^WorkSuitability") or r.item:find("^SkillCard"), "no flavour for an unknown boss") end
end)

T.test("A2 an unknown item id drops its line only, never the table", function()
  local gone = { Money = true }
  local plan, notes = R.checkLootTable(lootRaw, function(id) return not gone[id] end)
  T.eq(#notes, 9, "one note per bracket")
  T.contains(notes[1], "item Money is not a row of the item table")
  for b, br in pairs(plan.brackets) do
    T.eq(#br.always, #sureLines(b) - 1, "bracket " .. b .. " keeps its other sure lines")
    T.eq(#br.soul, #SOULS[b]); T.eq(br.book, BOOK[b])
    for _, l in ipairs(br.always) do T.truthy(l.item ~= "Money") end
  end
  -- one option of a one-of line
  local p2, n2 = R.checkLootTable(lootRaw, function(id) return id ~= "PalUpgradeStone2" end)
  T.eq(#p2.brackets[30].soul, 1); T.eq(p2.brackets[30].soul[1].item, "PalUpgradeStone")
  T.eq(#p2.brackets[40].soul, 1); T.eq(p2.brackets[40].soul[1].item, "PalUpgradeStone3")
  T.eq(#n2, 3, "brackets 30, 40, 50")
  -- a skill card: that card only
  local p3, n3 = R.checkLootTable(lootRaw, function(id) return id ~= "SkillCard_PowerBall" end)
  T.eq(p3.bosses.GYM_MoonQueen.cards[2], false); T.eq(p3.bosses.GYM_MoonQueen.cards[1], "SkillCard_AirBlade"); T.eq(p3.bosses.GYM_MoonQueen.cards[3], "SkillCard_BlastCanon")
  T.eq(#n3, 1)
  local lost = roll(p3, "GYM_MoonQueen", 60, 0)
  for _, r in ipairs(lost) do T.falsy(r.item:find("^SkillCard"), "bracket 60 asks card 2: nothing") end
  T.truthy(asText(roll(p3, "GYM_MoonQueen", 80, 0)):find("SkillCard_BlastCanon", 1, true), "card 3 still drops")
  -- a book: the other book gives on the same chance, without a pick draw
  local p4 = R.checkLootTable(lootRaw, function(id) return id ~= "WorkSuitability_AddTicket_Handcraft" end)
  T.eq(#p4.bosses.GYM_MoonQueen.books, 1)
  T.truthy(asText(roll(p4, "GYM_MoonQueen", 20, 0)):find("WorkSuitability_AddTicket_ProductMedicine", 1, true))
  -- every id of the table unreadable: nothing kept, one note per line, no crash
  local p5, n5 = R.checkLootTable(lootRaw, function() return nil end)
  T.eq(p5.lines, 0); T.truthy(#n5 > 9); T.contains(n5[1], "cannot be read")
  T.eq(#R.rollBracket(p5, "GYM_MoonQueen", 40, function() return 0 end), 0)
  -- bad numbers and ids drop their line
  local p6, n6 = R.checkLootTable({ brackets = { [20] = { always = { { item = "Money", min = 0, max = 1 }, { item = "Money", min = 5, max = 2 }, { item = "bad id!" }, "x", { item = "Money", min = 3, max = 3 } },
    extra = { { item = "Money", chance = 2 } }, book = 2, card = { n = 9, chance = 0.5 } }, [25] = {}, [120] = {} } }, allExist)
  T.eq(#p6.brackets[20].always, 1); T.eq(p6.brackets[20].always[1].min, 3)
  T.eq(#p6.brackets[20].extra, 0); T.eq(p6.brackets[20].book, nil); T.eq(p6.brackets[20].card, nil)
  T.eq(p6.brackets[25], nil); T.eq(p6.brackets[120], nil)
  T.truthy(#n6 >= 8, "a note for each")
  local p7, n7 = R.checkLootTable("nonsense", allExist)
  T.eq(p7.lines, 0); T.eq(#n7, 1)
end)

T.test("A2 the roll order is fixed: sure lines, one-of, extra lines, book, card, Lotus", function()
  local plan = R.checkLootTable(lootRaw, allExist)
  local out = roll(plan, "GYM_Horus", 70, 0)
  local order = {}
  for _, r in ipairs(out) do order[#order + 1] = r.item end
  T.eq(table.concat(order, ","), "Money,DogCoin,ExpBoost_04,PalSphere_Legend,PalSphere_Ultimate,PalUpgradeStone3,LvUP_01,Rankup_Arbitrary,WorkSuitability_AddTicket_EmitFlame,SkillCard_Inferno,Lotus_weight_02")
  T.eq(R.lootText(roll(plan, "GYM_Horus", 20, 0)), "Money x500, DogCoin x30, ExpBoost_03 x20, PalSphere x5, PalSphere_Mega x3, PalUpgradeStone x3, WorkSuitability_AddTicket_EmitFlame x1, Lotus_weight_02 x1")
end)

-- ================================================================ A1 the gate (pure parts)

T.test("A1 tower key spellings: case and an enum prefix do not matter", function()
  T.eq(R.normKey("GrassBoss"), "grassboss"); T.eq(R.normKey("EPalBossType::GrassBoss"), "grassboss"); T.eq(R.normKey("  gRassBoss "), "grassboss")
  T.eq(R.normKey(nil), ""); T.eq(R.normKey(42), "")
  local cfg = R.checkConfig(cfgRaw)
  local want = R.wantedKeys(cfg, "GYM_MoonQueen")
  T.truthy(want.sakurajimaboss, "the config's name"); T.truthy(want.gym_moonqueen, "the boss's own id"); T.falsy(want.grassboss)
  local all = R.allTowerKeys(cfg)
  T.truthy(all.grassboss and all.worldtreeboss and all.vikingboss and all.gym_horus, "every tower the mod knows")
end)

T.test("A1 gate: a flag read against a boss gives yes, no, or unreadable", function()
  local cfg = R.checkConfig(cfgRaw)
  local want, all = R.wantedKeys(cfg, "GYM_MoonQueen"), R.allTowerKeys(cfg)
  local function flags(...) local l = {}; for _, kv in ipairs({ ... }) do l[#l + 1] = { key = kv[1], value = kv[2] } end; return l end
  T.eq(R.beatenFrom(flags({ "GrassBoss", true }, { "SakurajimaBoss", true }), want, all), true, "the boss's tower is true")
  T.eq(R.beatenFrom(flags({ "EPalBossType::SakurajimaBoss", true }), want, all), true, "an enum-prefixed key")
  T.eq(R.beatenFrom(flags({ "GYM_MoonQueen", true }), want, all), true, "the boss id as key")
  T.eq(R.beatenFrom(flags({ "GrassBoss", true }, { "ForestBoss", true }), want, all), false, "other towers only: not beaten")
  T.eq(R.beatenFrom(flags({ "SakurajimaBoss", false }), want, all), false, "the key present but false")
  T.eq(R.beatenFrom(flags(), want, all), false, "an empty flag: nothing beaten")
  local v, why = R.beatenFrom(flags({ "1", true }, { "2", true }), want, all)
  T.eq(v, nil); T.contains(why, "unknown key")
  T.eq(R.beatenFrom(nil, want, all), nil)
  T.eq(R.beatenFrom(flags({ "SakurajimaBoss", false }, { "SakurajimaBoss", true }), want, all), true, "any true entry counts")
end)

T.test("R2 gate: a key the mod does not know beside known ones is never a silent no", function()
  local cfg = R.checkConfig(cfgRaw)
  local all = R.allTowerKeys(cfg)
  local function flags(...) local l = {}; for _, kv in ipairs({ ... }) do l[#l + 1] = { key = kv[1], value = kv[2] } end; return l end
  local axel = R.wantedKeys(cfg, "GYM_ThunderDragonMan")
  local v, why = R.beatenFrom(flags({ "GrassBoss", true }, { "DarkIslandBoss", true }), axel, all)
  T.eq(v, nil, "a known key and an unknown one, none wanted: unreadable, not false"); T.contains(why, "unknown key")
  T.eq((R.beatenFrom(flags({ "DarkIslandBoss", false }, { "GrassBoss", false }), axel, all)), nil, "an unknown key with a false value too")
  T.eq((R.beatenFrom(flags({ "DarkIslandBoss", true }, { "ElectricBoss", true }), axel, all)), true, "a wanted key that is true still wins")
  T.eq((R.beatenFrom(flags({ "GrassBoss", true }, { "ForestBoss", false }), axel, all)), false, "only known keys: a real no")
end)

T.test("R2 gate: the expedition table's spelling (VolcanoBoss, SkyIslandBoss) is a known tower, no longer a name for Axel", function()
  local cfg = R.checkConfig(cfgRaw)
  local all = R.allTowerKeys(cfg)
  local function flags(...) local l = {}; for _, kv in ipairs({ ... }) do l[#l + 1] = { key = kv[1], value = kv[2] } end; return l end
  local axel = R.wantedKeys(cfg, "GYM_ThunderDragonMan")
  T.truthy(axel.electricboss, "Axel's own tower, read on the real server")
  T.falsy(axel.volcanoboss, "round 4: the real key is ElectricBoss, the expedition table's spelling is no longer a name for Axel")
  T.truthy(all.volcanoboss, "but VolcanoBoss stays a known tower: a flag that holds it is not 'unknown'")
  T.eq((R.beatenFrom(flags({ "GrassBoss", true }, { "VolcanoBoss", true }), axel, all)), false, "a known tower of another name: a real no, not unreadable")
  local zoe = R.wantedKeys(cfg, "GYM_ElecPanda")
  T.eq((R.beatenFrom(flags({ "VolcanoBoss", true }), zoe, all)), false, "VolcanoBoss is a known tower: Zoe's answer is a real no")
  T.truthy(all.skyislandboss, "the expedition table's Sky Island tower is known")
  T.falsy(all.darkislandboss, "DarkIslandBoss stays unknown until it is mapped to a boss")
end)

-- ---------------------------------------------------------------- round 4, F1: the real keys of the game

-- what the real server's TowerBossDefeatFlag held for a player who had beaten five towers (2026-11-28)
local REAL_KEYS = { "BOSS_BATTLE_NAME_GrassBoss", "BOSS_BATTLE_NAME_ForestBoss", "BOSS_BATTLE_NAME_ElectricBoss", "BOSS_BATTLE_NAME_DesertBoss", "BOSS_BATTLE_NAME_SnowBoss" }
local FIVE = {   -- the five known towers: boss id, the bare tower name
  { "GYM_ElecPanda", "GrassBoss" }, { "GYM_LilyQueen", "ForestBoss" }, { "GYM_ThunderDragonMan", "ElectricBoss" },
  { "GYM_Horus", "DesertBoss" }, { "GYM_BlackGriffon", "SnowBoss" },
}
local function flagList(...) local l = {}; for _, kv in ipairs({ ... }) do l[#l + 1] = { key = kv[1], value = kv[2] } end; return l end

T.test("F1 tower keys: the five known keys, with and without the BOSS_BATTLE_NAME_ prefix, in any case", function()
  local cfg = R.checkConfig(cfgRaw)
  local all = R.allTowerKeys(cfg)
  T.eq(R.normKey("BOSS_BATTLE_NAME_GrassBoss"), "grassboss"); T.eq(R.normKey("GrassBoss"), "grassboss")
  T.eq(R.normKey("boss_battle_name_GRASSBOSS"), "grassboss"); T.eq(R.normKey("  BOSS_BATTLE_NAME_GrassBoss "), "grassboss")
  T.eq(R.normKey("EPalBossType::BOSS_BATTLE_NAME_GrassBoss"), "grassboss")
  for _, e in ipairs(FIVE) do
    local want = R.wantedKeys(cfg, e[1])
    T.eq((R.beatenFrom(flagList({ "BOSS_BATTLE_NAME_" .. e[2], true }), want, all)), true, e[1] .. " with the prefix")
    T.eq((R.beatenFrom(flagList({ e[2], true }), want, all)), true, e[1] .. " without the prefix")
    T.eq((R.beatenFrom(flagList({ "boss_battle_name_" .. e[2]:lower(), true }), want, all)), true, e[1] .. " in lower case")
    T.eq((R.beatenFrom(flagList({ "BOSS_BATTLE_NAME_" .. e[2], false }), want, all)), false, e[1] .. " present but false")
  end
end)

T.test("F1 tower keys: the real flag of the real server answers yes for the five and a real no for the two guesses", function()
  local cfg = R.checkConfig(cfgRaw)
  local all = R.allTowerKeys(cfg)
  local real = {}
  for _, k in ipairs(REAL_KEYS) do real[#real + 1] = { k, true } end
  for _, e in ipairs(FIVE) do
    T.eq((R.beatenFrom(flagList(table.unpack(real)), R.wantedKeys(cfg, e[1]), all)), true, e[1])
  end
  T.eq((R.beatenFrom(flagList(table.unpack(real)), R.wantedKeys(cfg, "GYM_MoonQueen"), all)), false, "Saya: a known flag with no Sakurajima tower is a real no")
  T.eq((R.beatenFrom(flagList(table.unpack(real)), R.wantedKeys(cfg, "GYM_SnowTigerBeastman"), all)), false, "Bjorn likewise")
  -- the key of one tower does not open another's
  T.eq((R.beatenFrom(flagList({ "BOSS_BATTLE_NAME_GrassBoss", true }), R.wantedKeys(cfg, "GYM_LilyQueen"), all)), false)
end)

T.test("F1 tower keys: the shipped config names the five known keys with the prefix and marks Saya and Bjorn as read in the game text", function()
  local cfg = R.checkConfig(cfgRaw)
  for _, e in ipairs(FIVE) do
    T.eq(cfg.towerKeys[e[1]][1], "BOSS_BATTLE_NAME_" .. e[2], e[1])
    T.eq(#cfg.towerKeys[e[1]], 1)
  end
  T.eq(cfg.towerKeys.GYM_MoonQueen[1], "BOSS_BATTLE_NAME_SakurajimaBoss", "Saya, a guess")
  T.eq(cfg.towerKeys.GYM_SnowTigerBeastman[1], "BOSS_BATTLE_NAME_VikingBoss", "Bjorn, a guess")
  local f = assert(io.open(mod .. "/config.lua", "r")); local text = f:read("a"); f:close()
  T.truthy(text:find('GYM_MoonQueen         = { "BOSS_BATTLE_NAME_SakurajimaBoss" },  -- Saya: game text, not seen in a flag yet', 1, true), "Saya's line says where her key comes from")
  T.truthy(text:find('GYM_SnowTigerBeastman = { "BOSS_BATTLE_NAME_VikingBoss" },      -- Bjorn: game text, not seen in a flag yet', 1, true), "Bjorn's line says where his key comes from")
  for _, e in ipairs(FIVE) do T.truthy(text:find('{ "BOSS_BATTLE_NAME_' .. e[2] .. '" },', 1, true) and not text:find('BOSS_BATTLE_NAME_' .. e[2] .. '" },[^\n]*GUESS'), e[2] .. " is not a guess") end
end)

T.test("F1 tower keys: an unknown key in a player's flags still reads unreadable, never a silent no", function()
  local cfg = R.checkConfig(cfgRaw)
  local all = R.allTowerKeys(cfg)
  local saya = R.wantedKeys(cfg, "GYM_MoonQueen")
  for _, key in ipairs({ "BOSS_BATTLE_NAME_DarkIslandBoss", "DarkIslandBoss", "BOSS_BATTLE_NAME_SomethingNew", "1" }) do
    local v, why = R.beatenFrom(flagList({ "BOSS_BATTLE_NAME_GrassBoss", true }, { key, true }), saya, all)
    T.eq(v, nil, key .. " beside a known key"); T.contains(why or "", "unknown key")
    T.eq((R.beatenFrom(flagList({ key, false }), saya, all)), nil, key .. " alone, false")
  end
  -- a wanted key that is true still wins over an unknown one, prefixed or not
  T.eq((R.beatenFrom(flagList({ "BOSS_BATTLE_NAME_DarkIslandBoss", true }, { "BOSS_BATTLE_NAME_SakurajimaBoss", true }), saya, all)), true)
  -- the prefix alone, or nothing, is not a tower
  T.eq((R.beatenFrom(flagList({ "BOSS_BATTLE_NAME_", true }), saya, all)), nil)
end)

T.test("A1 review: entries of the flag that could not be read make a 'not beaten' unreadable, unless the wanted key was read true", function()
  local cfg = R.checkConfig(cfgRaw)
  local all = R.allTowerKeys(cfg)
  local saya = R.wantedKeys(cfg, "GYM_MoonQueen")
  local grass = flagList({ "BOSS_BATTLE_NAME_GrassBoss", true })
  local v, why, kind = R.beatenFrom(grass, saya, all, 1)
  T.eq(v, nil, "one unreadable entry: it may be Saya's"); T.contains(why or "", "unreadable entry"); T.eq(kind, "unreadable")
  T.eq((R.beatenFrom(grass, saya, all, 0)), false, "none left out: a real no")
  T.eq((R.beatenFrom(grass, saya, all)), false, "no count given: as before")
  T.eq((R.beatenFrom(flagList({ "BOSS_BATTLE_NAME_SakurajimaBoss", true }), saya, all, 3)), true, "the wanted key read true wins")
  T.eq((R.beatenFrom(flagList({ "BOSS_BATTLE_NAME_SakurajimaBoss", false }), saya, all, 1)), nil, "the wanted key read false and an entry left out")
  local _, _, k2 = R.beatenFrom(flagList({ "BOSS_BATTLE_NAME_DarkIslandBoss", false }), saya, all, 1)
  T.eq(k2, "unknown", "an unknown key is named first")
  T.eq((select(3, R.beatenFrom(nil, saya, all))), "flags")
end)

-- ---------------------------------------------------------------- round 4, F3: the announcement (pure parts)

T.test("F3 announce text: exactly 'Tower Boss Raid: <boss name> leads the <faction> raid', the name from the config's table", function()
  local cfg = R.checkConfig(cfgRaw)
  T.eq((R.announceText(cfg, "GYM_MoonQueen", "Ninja")), "Tower Boss Raid: Saya leads the Ninja raid")
  local expect = { GYM_ElecPanda = "Zoe", GYM_LilyQueen = "Lily", GYM_ThunderDragonMan = "Axel", GYM_Horus = "Marcus", GYM_BlackGriffon = "Victor",
    GYM_MoonQueen = "Saya", GYM_SnowTigerBeastman = "Bjorn" }
  for id, name in pairs(expect) do
    T.eq(cfg.bossNames[id], name, id)
    T.eq((R.announceText(cfg, id, "FireCult")), "Tower Boss Raid: " .. name .. " leads the FireCult raid")
  end
  T.eq((R.announceText({ bossNames = {} }, "GYM_Other", "Ninja")), "Tower Boss Raid: GYM_Other leads the Ninja raid", "no line in the table: the id")
  local t, why = R.announceText(cfg, "GYM_MoonQueen", "Ni nja"); T.eq(t, nil); T.contains(why, "faction")
  t, why = R.announceText(cfg, "GYM_MoonQueen", nil); T.eq(t, nil)
  t, why = R.announceText(cfg, "bad id!", "Ninja"); T.eq(t, nil); T.contains(why, "boss id")
end)

T.test("F3 config: announce is on by default and only the value false switches it off; the names are checked", function()
  T.eq(R.checkConfig(cfgRaw).announce, true, "the shipped config has it on")
  T.eq(R.checkConfig(nil).announce, true, "a config with no such line: on")
  T.eq(R.checkConfig({ announce = "no" }).announce, true); T.eq(R.checkConfig({ announce = 0 }).announce, true)
  T.eq(R.checkConfig({ announce = true }).announce, true)
  T.eq(R.checkConfig({ announce = false }).announce, false)
  local c, n = R.checkConfig({ bossNames = { GYM_A = "Saya", GYM_B = "", GYM_C = "x\ny", GYM_D = string.rep("a", 41), ["bad id"] = "Z", GYM_E = 5, GYM_F = "<b>hi</b>", GYM_G = "Mr. O'Neil-2" } })
  T.eq(c.bossNames.GYM_A, "Saya"); T.eq(c.bossNames.GYM_G, "Mr. O'Neil-2")
  for _, k in ipairs({ "GYM_B", "GYM_C", "GYM_D", "bad id", "GYM_E", "GYM_F" }) do T.eq(c.bossNames[k], nil, k) end
  T.eq(#n, 6, "a note for each name dropped")
  T.eq(#select(2, R.checkConfig({ bossNames = 5 })), 1, "a bossNames that is not a table is ignored with a note")
  T.truthy(R.validAnnounceText("Hello world 1.")); T.falsy(R.validAnnounceText("")); T.falsy(R.validAnnounceText("a\nb")); T.falsy(R.validAnnounceText(string.rep("a", 201)))
  T.falsy(R.validAnnounceText("caf\195\169")); T.falsy(R.validAnnounceText(nil))
end)

T.test("A1 gate: the answer from the online members of the clan", function()
  local function d(list, known) local a, c = R.gateDecide(list, known ~= false); return a, c end
  T.eq(d({ { clan = "member", beaten = true } }), "yes")
  T.eq(d({ { clan = "member", beaten = false }, { clan = "member", beaten = true } }), "yes", "one is enough")
  T.eq(d({ { clan = "member", beaten = true }, { clan = nil } }), "yes", "a yes stands even when another player cannot be read")
  T.eq(d({ { clan = "member", beaten = false } }), "no")
  T.eq(d({ { clan = "other", beaten = true }, { clan = "member", beaten = false } }), "no", "a player of another clan never counts")
  T.eq(d({ { clan = "other" } }), "no", "no member online")
  T.eq(d({}), "no", "nobody connected")
  T.eq(d({ { clan = "member", beaten = false }, { clan = "member" } }), "unreadable", "a member whose record cannot be read")
  T.eq(d({ { clan = "member", beaten = false }, { clan = nil } }), "unreadable", "a player whose clan cannot be read")
  T.eq(d({ { clan = "member", beaten = true } }, false), "yes", "yes needs no clan id of the base: a member was matched")
  T.eq(d({ { clan = "other" } }, false), "unreadable", "the base's own clan is not known")
  local a, c = d({ { clan = "member", beaten = true }, { clan = "member", beaten = false }, { clan = "member" }, { clan = "other" }, { clan = nil } })
  T.eq(c.online, 3); T.eq(c.yes, 1); T.eq(c.no, 1); T.eq(c.unknown, 2)
end)

T.test("config check: bad values fall back with a note, good ones stay", function()
  local cfg, notes = R.checkConfig({ bossChance = 2, chanceStart = 0.1, minLevel = "x", maxLevel = 50, playerRadiusCm = 5000, raiseGoons = false, goonLevelOffset = 10, dev = true, raidIdleResetSeconds = 5 })
  T.eq(cfg.bossChance, nil, "bossChance is gone"); T.contains(notes[1], "bossChance is gone"); T.eq(cfg.chanceStart, 0.1)
  T.eq(cfg.minLevel, 20); T.eq(cfg.maxLevel, 50); T.eq(cfg.playerRadiusCm, 5000)
  T.eq(cfg.raiseGoons, false); T.eq(cfg.goonLevelOffset, nil, "the offset is gone"); T.eq(cfg.dev, true); T.eq(cfg.raidIdleResetSeconds, 1800)
  T.eq(#notes, 4, "bossChance, minLevel, raidIdleResetSeconds and the gone goonLevelOffset")
  local d = R.checkConfig(nil)
  T.eq(d.dev, false, "dev is off unless the config says true"); T.eq(d.raiseGoons, true)
  T.eq(R.checkConfig({ dev = "yes" }).dev, false)
  T.eq(math.type(R.checkConfig({ minLevel = 25.0 }).minLevel), "integer")
  local real = R.checkConfig(cfgRaw)
  T.eq(real.dev, false, "the shipped config has dev off"); T.eq(real.chanceStart, 0.0); T.eq(real.chanceStep, 0.10); T.eq(real.minLevel, 20)
  T.eq(real.goonLevelOffset, nil); T.eq(real.raiseGoons, true)
  T.eq(real.requireBeaten, true, "the gate is on in the shipped config"); T.eq(real.gateUnreadable, "no boss"); T.eq(real.lootTo, "clan in base")
  T.eq(real.maxLevel, 100, "the shipped ceiling is 100, above the game's cap of 80")
  T.eq(real.loot, nil, "the flat loot list is gone: the table is loot.lua")
  T.eq(real.logMaxKB, 512, "the log cap of the shipped config")
  local c2, n2 = R.checkConfig({ logMaxKB = 4 })
  T.eq(c2.logMaxKB, 512); T.eq(#n2, 1)
  T.eq(R.checkConfig({ logMaxKB = 64 }).logMaxKB, 64)
  -- the gate and the loot receivers
  local g, gn = R.checkConfig({ requireBeaten = false, gateUnreadable = "boss", lootTo = "anyone in base" })
  T.eq(g.requireBeaten, false); T.eq(g.gateUnreadable, "boss"); T.eq(g.lootTo, "anyone in base"); T.eq(#gn, 0)
  local bad, bn = R.checkConfig({ gateUnreadable = "maybe", lootTo = "everyone", towerKeys = { GYM_A = "GrassBoss", GYM_B = { "x", "y" }, ["bad id"] = { "Z" }, GYM_C = { "bad key!" }, GYM_D = {} } })
  T.eq(bad.gateUnreadable, "no boss"); T.eq(bad.lootTo, "clan in base"); T.eq(#bn, 5)
  T.eq(bad.towerKeys.GYM_A[1], "GrassBoss"); T.eq(#bad.towerKeys.GYM_B, 2); T.eq(bad.towerKeys["bad id"], nil); T.eq(bad.towerKeys.GYM_C, nil); T.eq(bad.towerKeys.GYM_D, nil)
  T.eq(R.checkConfig({ requireBeaten = "no" }).requireBeaten, true, "only the value false switches the gate off")
  T.eq(#select(2, R.checkConfig({ towerKeys = 5 })), 1, "towerKeys that is not a table is ignored with a note")
end)

T.test("P6 within: horizontal distance, a missing position is never near", function()
  local ok, d = R.within({ x = 0, y = 0, z = 500 }, { x = 3000, y = 4000, z = 0 }, 5000)
  T.truthy(ok); T.eq(d, 5000.0)
  T.falsy((R.within({ x = 0, y = 0 }, { x = 3000, y = 4001 }, 5000)))
  T.falsy((R.within(nil, { x = 0, y = 0 }, 5000)))
  T.falsy((R.within({ x = 0 }, { x = 0, y = 0 }, 5000)))
end)

T.test("P7 text helpers: log line, reply, command parsing", function()
  T.eq(X.logLine("12:00:00", "a\nb"), "12:00:00 a b")
  T.eq(X.reply("t1", true, ""), "t1 OK done")
  T.eq(X.reply("t1", false, "no"), "t1 ERR no")
  local c = X.parseCommand("abc status")
  T.eq(c.id, "abc"); T.eq(c.verb, "status"); T.eq(#c.args, 0)
  c = X.parseCommand("abc2 Roster 3")
  T.eq(c.verb, "roster"); T.eq(c.args[1], "3")
  local bad, err, id = X.parseCommand("abc")
  T.eq(bad, nil); T.eq(id, "abc"); T.contains(err, "missing verb")
  T.eq((X.parseCommand("   ")), nil)
  T.eq((X.parseCommand("bad!id status")), nil)
  T.eq(X.parseInt("12", 1, 64), 12); T.eq((X.parseInt("0", 1, 64)), nil); T.eq((X.parseInt("1.5", 1, 64)), nil)
  T.eq(#X.oneLine(string.rep("x", 5000), 100), 100)
end)

T.test("F7 a tracker record holds plain values only", function()
  local tr = R.newTracker()
  local rec = step(tr, "a", { total = 1 })
  rec.pre = { level = 10, gid = { A = 1, B = 2, C = 3, D = 4 }, pos = { x = 1.0, y = 2.0, z = 3.0 } }
  local function plain(v, path)
    local t = type(v)
    if t == "table" then
      T.eq(getmetatable(v), nil, path .. " has no metatable")
      for k, x in pairs(v) do plain(x, path .. "." .. tostring(k)) end
    else
      T.truthy(t == "number" or t == "string" or t == "boolean", path .. " is a " .. t)
    end
  end
  plain(rec, "rec")
end)

-- ================================================================ round 3

T.test("R3 the shipped config: the seven tower levels, read in the 1.0.5 game", function()
  local real = R.checkConfig(cfgRaw)
  local want = { GYM_ElecPanda = 20, GYM_LilyQueen = 20, GYM_ThunderDragonMan = 30, GYM_Horus = 40, GYM_BlackGriffon = 50, GYM_MoonQueen = 55, GYM_SnowTigerBeastman = 60 }
  for id, lv in pairs(want) do T.eq(real.minBossLevel[id], lv, id) end
  local n = 0
  for _ in pairs(real.minBossLevel) do n = n + 1 end
  T.eq(n, 7)
  local f = assert(io.open(mod .. "/config.lua", "r")); local text = f:read("a"); f:close()
  T.contains(text, "tower levels READ in the 1.0.5 game"); T.falsy(text:find("FROM CLAUDE'S MEMORY", 1, true), "the old memory note is gone")
end)

T.test("R3 config check: minBossLevel entries are checked, a boss above the ceiling is said", function()
  local c, n = R.checkConfig({ minBossLevel = { GYM_A = 30, ["bad id"] = 5, GYM_B = 0, GYM_C = 12.5, GYM_D = "x", GYM_E = 60.0 } })
  T.eq(c.minBossLevel.GYM_A, 30); T.eq(c.minBossLevel.GYM_E, 60); T.eq(math.type(c.minBossLevel.GYM_E), "integer")
  T.eq(c.minBossLevel["bad id"], nil); T.eq(c.minBossLevel.GYM_B, nil); T.eq(c.minBossLevel.GYM_C, nil); T.eq(c.minBossLevel.GYM_D, nil)
  T.eq(#n, 4, "four entries ignored with a note")
  local c2, n2 = R.checkConfig({ maxLevel = 50, minBossLevel = { GYM_E = 60, GYM_A = 30 } })
  T.eq(#n2, 1); T.contains(n2[1], "GYM_E"); T.contains(n2[1], "can never come")
  T.eq(c2.minBossLevel.GYM_E, 60, "kept: it only never comes")
  T.eq(#select(2, R.checkConfig({ minBossLevel = 5 })), 1, "a minBossLevel that is not a table is ignored with a note")
  T.eq(next(R.checkConfig({}).minBossLevel), nil, "no table: no minimum")
end)

T.test("R4 config check: chanceStart and chanceStep, defaults 0% and 10%, bad values fall back", function()
  local d = R.checkConfig({})
  T.eq(d.chanceStart, 0.0); T.eq(d.chanceStep, 0.10)
  local c, n = R.checkConfig({ chanceStart = 2, chanceStep = "x" })
  T.eq(c.chanceStart, 0.0); T.eq(c.chanceStep, 0.10); T.eq(#n, 2)
  local c2 = R.checkConfig({ chanceStart = 0.1, chanceStep = 0 })
  T.eq(c2.chanceStart, 0.1); T.eq(c2.chanceStep, 0)
end)

T.test("R4 the chance draw: 1 or more is a hit and 0 or less a miss with no draw, else a draw below the chance hits", function()
  local function rng(v) return function() return v end
  end
  local function none() error("no draw may be made") end
  local hit, draw = R.roll(1, none); T.eq(hit, true); T.eq(draw, nil)
  hit, draw = R.roll(1.5, none); T.eq(hit, true); T.eq(draw, nil)
  hit, draw = R.roll(0, none); T.eq(hit, false); T.eq(draw, nil)
  hit, draw = R.roll(-1, none); T.eq(hit, false); T.eq(draw, nil)
  hit, draw = R.roll(0.25, rng(0.2)); T.eq(hit, true); T.eq(draw, 0.2)
  hit, draw = R.roll(0.25, rng(0.25)); T.eq(hit, false, "a draw EQUAL to the chance is a miss: it must be below"); T.eq(draw, 0.25)
  hit, draw = R.roll(0.25, rng(0.9)); T.eq(hit, false); T.eq(draw, 0.9)
end)

T.test("R4 the chance steps: 5, 10, 15, 20, 25 ... capped at 1", function()
  local cfg = { chanceStart = 0.05, chanceStep = 0.05 }
  local got = {}
  for step = 0, 4 do got[#got + 1] = string.format("%.2f", R.chanceAt(cfg, step)) end
  T.eq(table.concat(got, " "), "0.05 0.10 0.15 0.20 0.25")
  T.eq(R.chanceAt(cfg, 19), 1, "step 19 reaches 1 (floating point included)")
  T.eq(R.chanceAt(cfg, 500), 1, "never above 1")
  T.eq(R.maxStep(cfg), 19)
  T.eq(R.maxStep({ chanceStart = 0.05, chanceStep = 0 }), 0, "a step that adds nothing has no cap to reach")
  T.eq(R.maxStep({ chanceStart = 1, chanceStep = 0.05 }), 0)
  T.eq(R.maxStep({ chanceStart = 0.3, chanceStep = 0.3 }), 3)
  T.eq(R.chanceAt({ chanceStart = 0, chanceStep = 0 }, 3), 0)
end)

T.test("R4 the clan key is made of the four guild numbers, nothing else gives one", function()
  T.eq(R.clanKey({ A = 1, B = -2, C = 3, D = 4 }), "1:-2:3:4")
  T.eq(R.clanKey({ A = 1.0, B = 2.0, C = 3.0, D = 4.0 }), "1:2:3:4")
  T.eq(R.clanKey({ A = 1, B = 2, C = 3 }), nil)
  T.eq(R.clanKey({ A = 1, B = 2, C = 3, D = 0.5 }), nil)
  T.eq(R.clanKey({ A = 1, B = 2, C = 3, D = math.huge }), nil)
  T.eq(R.clanKey(nil), nil); T.eq(R.clanKey("x"), nil)
end)

T.test("R4 the state file text: written whole, read back the same; any broken line breaks the whole file", function()
  local cfg = { chanceStart = 0.05, chanceStep = 0.05 }
  local text = R.stateText({ ["1:2:3:4"] = 2, unknown = 1, ["5:6:7:8"] = 0 })
  T.eq(text, "reprisal-state v1\n1:2:3:4=2\nunknown=1\nend\n", "sorted, a clan at the first step is not kept")
  local m = R.parseState(text, cfg)
  T.eq(m["1:2:3:4"], 2); T.eq(m.unknown, 1); T.eq(m["5:6:7:8"], nil)
  T.eq(R.parseState(R.stateText({}), cfg) ~= nil, true, "an empty state is a good file")
  T.eq(R.parseState(text:gsub("\n", "\r\n"), cfg)["1:2:3:4"], 2, "a file with Windows line ends reads too")
  local function broken(t, why)
    local m2, w = R.parseState(t, cfg)
    T.eq(m2, nil, why); T.truthy(w, why .. ": says why")
  end
  broken("", "empty"); broken("garbage", "garbage"); broken(nil, "nil")
  broken("reprisal-state v1\n1:2:3:4=2\n", "no tail line: a half-written file")
  broken("reprisal-state v2\n1:2:3:4=2\nend\n", "other version")
  broken("reprisal-state v1\n1:2:3:4=two\nend\n", "a step that is not a number")
  broken("reprisal-state v1\n1:2:3=2\nend\n", "three numbers")
  broken("reprisal-state v1\n1:2:3:4=2\n1:2:3:4=3\nend\n", "the same clan twice")
  broken("reprisal-state v1\nrm -rf=1\nend\n", "any other text")
  broken("reprisal-state v1\n1:2:3:4=99999999\nend\n", "a step of seven digits")
  T.eq(R.parseState("reprisal-state v1\n1:2:3:4=500\nend\n", cfg)["1:2:3:4"], 19, "a step above the cap is lowered to it")
  local many = { "reprisal-state v1" }
  for i = 1, R.MAX_CLANS + 1 do many[#many + 1] = i .. ":0:0:0=1" end
  many[#many + 1] = "end"
  broken(table.concat(many, "\n"), "more clans than the cap")
end)

T.test("R5 the tracker: a record made at OnInitialized has no wave and no row, and is adopted by the first wave", function()
  local tr = R.newTracker()
  local early = tr:early("k", { now = 1000 })
  T.eq(early.wave, 0); T.eq(early.row, nil); T.eq(early.fromInit, true); T.eq(tr:count(), 1)
  early.pre = { level = 52 }
  local rec, restart = tr:step("k", { row = "139", now = 1010, resetAfter = 1800, total = 3, fresh = true })
  T.eq(rec, early, "the same record"); T.eq(restart, nil, "adopted, not restarted, whatever the first-wave sign says")
  T.eq(rec.wave, 1); T.eq(rec.row, "139"); T.eq(rec.pre.level, 52, "what was prepared is kept")
  T.eq(tr:count(), 1)
  -- an announced raid whose first wave never came, then silence longer than the limit: the next wave starts a new record
  local tr2 = R.newTracker()
  local e2 = tr2:early("k", { now = 1000 })
  e2.pre = { level = 52 }
  local r2, why = tr2:step("k", { row = "139", now = 1000 + 1801, resetAfter = 1800, total = 3, fresh = true })
  T.eq(why, "idle"); T.eq(r2.pre, nil)
  -- a second OnInitialized under one key replaces the record
  local tr3 = R.newTracker()
  local a = tr3:early("k", { now = 1 }); a.pre = { level = 1 }
  local b, had = tr3:early("k", { now = 2 })
  T.truthy(had); T.eq(b.pre, nil); T.eq(tr3:count(), 1)
end)

T.test("R4 takeBossTurn: only a raid whose roll said boss, only at its last wave, once", function()
  local tr = R.newTracker()
  local function wave(key, total, hit)
    local rec = tr:step(key, { row = "1", now = 1000, resetAfter = 1800, total = total })
    if hit ~= nil and rec.decided == nil then rec.decided = hit and "hit" or "miss" end
    return rec, R.takeBossTurn(rec)
  end
  local _, a = wave("a", 2, true); T.eq(a, false)
  local ra, b = wave("a", 2, true); T.eq(b, true); T.eq(ra.placed, true)
  local _, c = wave("a", 2); T.eq(c, false, "a third fire never gives a second boss")
  local _, d = wave("b", 1, false); T.eq(d, false, "a roll that said no")
  local _, e = wave("c", 1); T.eq(e, false, "no roll at all")
  local _, f = wave("d", nil, true); T.eq(f, false, "an unknown total")
end)

-- ================================================================ the settings of a world (World Settings page)

local WID = "0123456789abcdef0123456789ABCDEF"
local BASE = { chanceStart = 0.05, chanceStep = 0.05, maxLevel = 100, minLevel = 20, requireBeaten = true, announce = false, bossCancelPercent = 300, bossChoice = "faction" }

T.test("W1 a world key is 32 hexadecimal characters, upper case; nothing else is one", function()
  T.eq(R.worldKey(WID), "0123456789ABCDEF0123456789ABCDEF")
  for _, bad in ipairs({ "", "0123", WID .. "0", WID:sub(1, 31) .. "g", "../../etc/passwd", WID:sub(1, 31) .. "\n", 12, true }) do
    T.eq(R.worldKey(bad), nil, tostring(bad))
  end
  T.eq(R.worldKey(nil), nil)
end)

T.test("W1 the page's defaults come from config.lua, as the page can hold them", function()
  local d = R.worldDefaults(BASE)
  T.eq(d.chanceStartPercent, 5); T.eq(d.chanceStepPercent, 5); T.eq(d.maxBossLevel, 100); T.eq(d.requireBeaten, true); T.eq(d.announce, false); T.eq(d.bossCancelPercent, 300); T.eq(d.randomBoss, false, "bossChoice faction: Random boss reads Off")
  T.eq(math.type(d.chanceStartPercent), "integer"); T.eq(math.type(d.maxBossLevel), "integer")
  local e = R.worldDefaults({ chanceStart = 0.045, chanceStep = 0.5, maxLevel = 0, requireBeaten = false, announce = true })
  T.eq(e.chanceStartPercent, 5, "4.5% is shown as the nearest whole percent")
  T.eq(e.chanceStepPercent, 40, "a step above the slider's end sits at its end")
  T.eq(e.maxBossLevel, 80, "0 in config.lua is the game's own cap")
  T.eq(e.requireBeaten, false); T.eq(e.announce, true)
  T.eq(e.bossCancelPercent, 300, "a config without the line shows the default")
  T.eq(R.worldDefaults({ bossCancelPercent = 255 }).bossCancelPercent, 260, "a price between two steps of 10 takes the nearest")
  T.eq(R.worldDefaults({ bossChoice = "random" }).randomBoss, true, "config.lua says random: the row reads On")
  T.eq(R.worldDefaults({ bossChoice = "faction" }).randomBoss, false); T.eq(R.worldDefaults({}).randomBoss, false, "a config without the line: regional")
  T.eq(R.worldDefaults({ bossCancelPercent = 100 }).bossCancelPercent, 100); T.eq(R.worldDefaults({ bossCancelPercent = 1000 }).bossCancelPercent, 1000)
  T.eq(R.worldDefaults({ chanceStart = 1, chanceStep = 0, maxLevel = 57 }).maxBossLevel, 55, "a level between two steps takes the nearest")
end)

T.test("W1 a world's values are made valid one by one: range, step, kind; what is missing takes the default", function()
  local d = R.worldDefaults(BASE)
  local v = R.worldClean({ chanceStartPercent = 250, chanceStepPercent = -3, maxBossLevel = 23, requireBeaten = 0, announce = 1 }, d)
  T.eq(v.chanceStartPercent, 100); T.eq(v.chanceStepPercent, 0); T.eq(v.maxBossLevel, 25); T.eq(v.requireBeaten, false); T.eq(v.announce, true)
  T.eq(R.worldClean({ maxBossLevel = 22 }, d).maxBossLevel, 20)
  T.eq(R.worldClean({ bossCancelPercent = 50 }, d).bossCancelPercent, 100, "never under the game's own price")
  T.eq(R.worldClean({ bossCancelPercent = 5000 }, d).bossCancelPercent, 1000)
  T.eq(R.worldClean({ bossCancelPercent = 347 }, d).bossCancelPercent, 350, "steps of 10")
  T.eq(R.worldClean({ bossCancelPercent = "x" }, d).bossCancelPercent, 300, "not a number: the default")
  T.eq(R.worldClean({ maxBossLevel = 98 }, d).maxBossLevel, 100)
  T.eq(R.worldClean({ maxBossLevel = 7 }, d).maxBossLevel, 20, "never under the slider's start")
  T.eq(R.worldClean({ chanceStartPercent = 12.4 }, d).chanceStartPercent, 12)
  local w = R.worldClean({ chanceStartPercent = "9", chanceStepPercent = 0 / 0, maxBossLevel = math.huge, requireBeaten = "yes" }, d)
  T.eq(w.chanceStartPercent, 5, "a text is not a number"); T.eq(w.chanceStepPercent, 5, "not a number"); T.eq(w.maxBossLevel, 100); T.eq(w.requireBeaten, true)
  T.eq(w.announce, false, "missing: the default")
  local n = R.worldClean(nil, d)
  for k, x in pairs(d) do T.eq(n[k], x, k) end
  T.eq(R.worldClean({ requireBeaten = false, announce = true }, d).requireBeaten, false, "false is a value, not a missing one")
  T.eq(R.worldClean({ randomBoss = 1 }, d).randomBoss, true); T.eq(R.worldClean({ randomBoss = true }, d).randomBoss, true)
  T.eq(R.worldClean({ randomBoss = 0 }, R.worldDefaults({ bossChoice = "random" })).randomBoss, false, "0 is Off, not missing"); T.eq(R.worldClean({ randomBoss = "x" }, d).randomBoss, false, "not a number: the default")
end)

T.test("W1 the file: worlds in key order, seventeen keys each, read back the same; what is not a world or a key is passed over", function()
  local d = R.worldDefaults(BASE)
  local worlds = {
    [R.worldKey(WID)] = R.worldClean({ chanceStartPercent = 20, chanceStepPercent = 0, maxBossLevel = 60, requireBeaten = false, announce = true }, d),
    ["000000000000000000000000000000AA"] = R.worldClean({}, d),
  }
  local text = R.worldsText(worlds)
  T.eq(text, R.WORLDS_HEAD .. "\n\n[000000000000000000000000000000AA]\nchanceStartPercent=5\nchanceStepPercent=5\nmaxBossLevel=100\nbossLevelBonus=0\nrequireBeaten=1\nannounce=0\nbossCancelPercent=300\nrandomBoss=0\nalphaChancePercent=20\nalphasAnyRegion=1\nraiseEscort=1\nenhancedChancePercent=50\nraidSizeMaxPercent=100\nraidGrowth=0\nenhancedBoss=1\nfightBack=1\nlootBonusPercent=0\n\n"
    .. "[0123456789ABCDEF0123456789ABCDEF]\nchanceStartPercent=20\nchanceStepPercent=0\nmaxBossLevel=60\nbossLevelBonus=0\nrequireBeaten=0\nannounce=1\nbossCancelPercent=300\nrandomBoss=0\nalphaChancePercent=20\nalphasAnyRegion=1\nraiseEscort=1\nenhancedChancePercent=50\nraidSizeMaxPercent=100\nraidGrowth=0\nenhancedBoss=1\nfightBack=1\nlootBonusPercent=0\n")
  local back, n = R.parseWorlds(text)
  T.eq(n, 2)
  for id, vals in pairs(worlds) do
    local c = R.worldClean(back[id], d)
    for k, x in pairs(vals) do T.eq(c[k], x, id .. "." .. k) end
  end
  local messy = "junk first\n[not a world]\nchanceStartPercent=99\n[" .. WID:lower() .. "]\r\nchanceStartPercent = 7\r\nunknownKey=3\nmaxBossLevel=4.5\nannounce=yes\n; a note\nrequireBeaten=0\n"
    .. "[another heading that is no world]\nchanceStartPercent=88\nrequireBeaten=1\n"
  local m, k = R.parseWorlds(messy)
  T.eq(k, 1, "one world, whatever the case of its heading")
  local got = m[R.worldKey(WID)]
  T.eq(got.chanceStartPercent, 7, "the lines under a later heading that is no world do not fall into this one"); T.eq(got.requireBeaten, 0)
  T.eq(got.unknownKey, nil); T.eq(got.maxBossLevel, nil, "4.5 is not a whole number: passed over"); T.eq(got.announce, nil)
  T.eq(select(2, R.parseWorlds("")), 0); T.eq(select(2, R.parseWorlds("\0\1\2")), 0)
  T.eq(R.parseWorlds(nil), nil)
  -- the seventh key: written 1 / 0, read back, and an ini of the older six-field version still loads (the key is missing: config.lua's value)
  local rd = R.worldDefaults({ bossChoice = "random" })
  local seven = R.worldsText({ [R.worldKey(WID)] = R.worldClean({ randomBoss = false }, rd) })
  T.contains(seven, "bossCancelPercent=300\nrandomBoss=0\nalphaChancePercent=20\nalphasAnyRegion=1\nraiseEscort=1\nenhancedChancePercent=50\nraidSizeMaxPercent=100\nraidGrowth=0\nenhancedBoss=1\nfightBack=1\nlootBonusPercent=0\n"); T.contains(R.worldsText({ [R.worldKey(WID)] = R.worldClean({}, rd) }), "randomBoss=1\n", "a world that says nothing takes config.lua's random")
  local seven2 = R.parseWorlds(seven)[R.worldKey(WID)]
  T.eq(seven2.randomBoss, 0, "read back as the number the file holds")
  T.eq(R.worldClean(seven2, rd).randomBoss, false, "a stored Off wins over a config that says random")
  local six = "[" .. WID .. "]\nchanceStartPercent=20\nchanceStepPercent=0\nmaxBossLevel=60\nrequireBeaten=0\nannounce=1\nbossCancelPercent=400\n"
  local old = R.parseWorlds(six)[R.worldKey(WID)]
  T.eq(old.randomBoss, nil, "an older file has no such key")
  T.eq(R.worldClean(old, R.worldDefaults({ bossChoice = "random" })).randomBoss, true, "missing: config.lua's value, random")
  T.eq(R.worldClean(old, R.worldDefaults({ bossChoice = "faction" })).randomBoss, false, "missing: config.lua's value, regional")
  T.eq(R.worldClean(old, rd).bossCancelPercent, 400, "the six keys it has are read as before")
  -- the same seven-field text, read by a parser that knows six keys: the extra line is passed over (the unknown-key rule)
  T.eq(R.parseWorlds(seven .. "futureKey=1\n")[R.worldKey(WID)].futureKey, nil, "an unknown key never reaches the values")
  local many = {}
  for i = 1, R.MAX_WORLDS + 1 do many[#many + 1] = string.format("[%032X]", i) end
  local none, why = R.parseWorlds(table.concat(many, "\n"))
  T.eq(none, nil); T.contains(why, "more than " .. R.MAX_WORLDS .. " worlds")
end)

T.test("W2 the boss level bonus (levelBonus): config 0-100, the page's fourth row, a world's own value reaches the raid code", function()
  T.eq(R.checkConfig({}).levelBonus, 0, "no line: +0%, the level as computed")
  T.eq(R.checkConfig({ levelBonus = 40 }).levelBonus, 40)
  local high, notes = R.checkConfig({ levelBonus = 150 })
  T.eq(high.levelBonus, 0, "out of range: the default"); T.truthy(#notes > 0, "and a note says so")
  T.eq(R.checkConfig({ levelBonus = -10 }).levelBonus, 0)
  T.eq(R.WORLD_FIELDS[4].key, "bossLevelBonus"); T.eq(R.WORLD_FIELDS[4].min, 0); T.eq(R.WORLD_FIELDS[4].max, 100); T.eq(R.WORLD_FIELDS[4].step, 5)
  T.eq(R.WORLD_FIELDS[3].max, 120, "the highest boss level goes up to 120 (PK, 2026-12-07)")
  T.eq(R.WORLD_FIELDS[2].max, 40, "the chance gained per raid goes up to 40% (PK, 2026-12-07: \"id let it ride to 40%\")")
  T.eq(R.worldDefaults({ levelBonus = 40 }).bossLevelBonus, 40); T.eq(R.worldDefaults({}).bossLevelBonus, 0)
  T.eq(R.worldDefaults({ levelBonus = 37 }).bossLevelBonus, 35, "steps of 5")
  local d = R.worldDefaults(BASE)
  T.eq(R.worldClean({ bossLevelBonus = -10 }, d).bossLevelBonus, 0); T.eq(R.worldClean({ bossLevelBonus = 900 }, d).bossLevelBonus, 100)
  T.eq(R.worldOverlay(BASE, R.worldClean({ bossLevelBonus = 75 }, d)).levelBonus, 75)
  T.eq(R.worldShow(R.WORLD_FIELDS[4], 0), "+0%"); T.eq(R.worldShow(R.WORLD_FIELDS[4], 75), "+75%")
  T.contains(R.worldLine(R.worldClean({ bossLevelBonus = 75 }, d)), "boss level bonus +75%")
  -- the raid crew and the loot bonus (rows 9 to 12)
  T.eq(R.WORLD_FIELDS[11].key, "raiseEscort"); T.eq(R.WORLD_FIELDS[12].key, "enhancedChancePercent"); T.eq(R.WORLD_FIELDS[13].key, "raidSizeMaxPercent"); T.eq(R.WORLD_FIELDS[14].key, "raidGrowth"); T.eq(R.WORLD_FIELDS[15].key, "enhancedBoss"); T.eq(R.WORLD_FIELDS[16].key, "fightBack"); T.eq(R.WORLD_FIELDS[17].key, "lootBonusPercent"); T.eq(#R.WORLD_FIELDS, 17)
  T.eq(R.worldDefaults({ raiseGoons = false }).raiseEscort, false); T.eq(R.worldDefaults({}).raiseEscort, true)
  T.eq(R.worldOverlay(BASE, R.worldClean({ raiseEscort = 0 }, d)).raiseGoons, false, "Off: the goons keep the game's level")
  local cd = R.worldDefaults({ fightBack = false, lootBonus = 70 })
  T.eq(cd.fightBack, false); T.eq(cd.lootBonusPercent, 70)
  local dd = R.worldDefaults({})
  T.eq(dd.fightBack, true, "a config without the line: on"); T.eq(dd.lootBonusPercent, 0)
  T.eq(dd.bodySeconds, nil, "the bodies are config.lua only (PK, 2026-12-07)"); T.eq(R.worldOverlay(BASE, R.worldClean({}, dd)).bodySeconds, nil, "a world never sets them")
  T.eq(dd.escortLevelGap, nil, "no gap any more (PK, 2026-12-07)")
  T.eq(R.worldShow(R.WORLD_FIELDS[17], 150), "+150%")
  local co = R.worldOverlay(BASE, R.worldClean({ fightBack = 0, lootBonusPercent = 33 }, d))
  T.eq(co.fightBack, false); T.eq(co.lootBonus, 30); T.eq(co.goonLevelOffset, nil)
  T.eq(R.checkConfig({}).lootBonus, 0); T.eq(R.checkConfig({ lootBonus = 200 }).lootBonus, 200); T.eq(R.checkConfig({ lootBonus = 201 }).lootBonus, 0)
  local rolled = { { item = "Money", count = 4400 }, { item = "Lotus", count = 1 } }
  T.eq(R.boostLoot(rolled, 0), rolled, "no bonus: the same list")
  local b = R.boostLoot(rolled, 40)
  T.eq(b[1].count, 6160); T.eq(b[2].count, 1, "1 +40% = 1.4: rounded, never fewer"); T.eq(rolled[1].count, 4400, "the rolled list is left alone")
  T.eq(R.boostLoot(rolled, 200)[2].count, 3); T.eq(math.type(R.boostLoot(rolled, 40)[1].count), "integer")
  local base = { players = { 50 }, pals = {}, baseLevel = 0, minLevel = 1, maxLevel = 120 }
  T.eq((R.bossLevel(base)), 50, "no bonus given: the level as computed")
  base.levelBonus = 20; T.eq((R.bossLevel(base)), 60, "PK's tooltip example: 50 with +20% is 60")
  base.levelBonus = 100; T.eq((R.bossLevel(base)), 100)
end)

T.test("AB2 the alpha plan: each alpha draws its own wave, none forced to the last; the escort level; pickAlphas draws each on its own", function()
  local function waves(plan, last) local t = {}; for w = 1, last do if plan[w] then t[#t + 1] = w .. "x" .. plan[w] end end; return table.concat(t, " ") end
  local function seq0(list) local i = 0; return function() i = i + 1; return list[i] end end
  local function noDraw() error("no draw expected") end
  -- each alpha draws its own wave from `earliest` to `last`, uniform: one draw each, in order, no forced alpha at the end
  T.eq(waves(R.alphaPlan(2, 4, 1, seq0({ 0.0, 0.0 })), 4), "1x2", "both in the same wave, the first")
  T.eq(waves(R.alphaPlan(2, 4, 1, seq0({ 0.3, 0.3 })), 4), "2x2", "both in one wave, not the last")
  T.eq(waves(R.alphaPlan(2, 4, 1, seq0({ 0.0, 0.3 })), 4), "1x1 2x1", "both early: nothing at the end")
  T.eq(waves(R.alphaPlan(2, 4, 1, seq0({ 0.0, 0.999 })), 4), "1x1 4x1", "spread")
  T.eq(waves(R.alphaPlan(2, 4, 1, seq0({ 0.999, 0.0 })), 4), "1x1 4x1", "the order of the draws does not matter")
  T.eq(waves(R.alphaPlan(4, 4, 1, seq0({ 0.0, 0.3, 0.6, 0.999 })), 4), "1x1 2x1 3x1 4x1")
  T.eq(waves(R.alphaPlan(1, 4, 1, seq0({ 0.2 })), 4), "1x1", "one alpha: its own wave, not forced to the last")
  T.eq(R.alphaPlan(1, 4, 1, seq0({ 0.249 }))[1], 1); T.eq(R.alphaPlan(1, 4, 1, seq0({ 0.25 }))[2], 1, "uniform: quarters")
  T.eq(R.alphaPlan(1, 4, 1, seq0({ 0.5 }))[3], 1); T.eq(R.alphaPlan(1, 4, 1, seq0({ 0.75 }))[4], 1)
  T.eq(waves(R.alphaPlan(3, 4, 3, seq0({ 0.0, 0.5, 0.999 })), 4), "3x1 4x2", "earliest 3: the waves gone are never drawn")
  T.eq(waves(R.alphaPlan(2, 4, 3, seq0({ 0.0, 0.0 })), 4), "3x2")
  T.eq(waves(R.alphaPlan(2, 4, 0, seq0({ 0.0, 0.0 })), 4), "1x2", "earliest below 1 reads as 1")
  T.eq(waves(R.alphaPlan(4, 2, 1, seq0({ 0.0, 0.0, 0.999, 0.999 })), 2), "1x2 2x2", "a 2-wave group")
  T.eq(waves(R.alphaPlan(2, 4, 4, noDraw), 4), "4x2", "earliest = last: no choice, no draw")
  T.eq(waves(R.alphaPlan(2, 3, 9, noDraw), 3), "3x2", "earliest past last: the last")
  T.eq(select(2, R.alphaPlan(2, 4, 1, seq0({ 0.6, 0.3 }))), 2, "the first wave that brings one is the smallest drawn")
  T.eq(select(2, R.alphaPlan(2, 4, 1, seq0({ 0.999, 0.999 }))), 4)
  -- a wave never takes more alphas than it holds: the extra move to the next planned wave, or are dropped
  local fit = { [2] = 3, [4] = 1 }
  local stay, extra, to = R.fitAlphaPlan(fit, 2, 1)
  T.eq(stay, 1); T.eq(extra, 2); T.eq(to, 4); T.eq(fit[2], 1); T.eq(fit[4], 3, "two moved to wave 4")
  fit = { [2] = 2, [3] = 1, [4] = 1 }
  stay, extra, to = R.fitAlphaPlan(fit, 2, 1)
  T.eq(to, 3, "the NEXT planned wave"); T.eq(fit[3], 2); T.eq(fit[4], 1)
  fit = { [3] = 2, [4] = 1 }
  stay, extra, to = R.fitAlphaPlan(fit, 4, 0)
  T.eq(stay, 1); T.eq(extra, 0, "a room under 1 changes nothing: the placement says why"); T.eq(fit[4], 1)
  fit = { [2] = 4 }
  stay, extra, to = R.fitAlphaPlan(fit, 2, 3)
  T.eq(stay, 3); T.eq(extra, 1); T.eq(to, nil, "no later wave: dropped"); T.eq(fit[2], 3)
  fit = { [2] = 2, [3] = 1 }
  stay, extra, to = R.fitAlphaPlan(fit, 2, 2)
  T.eq(stay, 2); T.eq(extra, 0); T.eq(fit[2], 2); T.eq(fit[3], 1, "it holds them all: nothing moves")
  fit = { [2] = 2, [3] = 1 }
  stay, extra = R.fitAlphaPlan(fit, 2, nil)
  T.eq(stay, 2); T.eq(extra, 0, "an unread room: the plan as it is")
  T.eq(fit[3], 1)
  T.eq(R.lastBossWave({ bossWave = 3, alphaLast = 4 }), 4); T.eq(R.lastBossWave({ total = 3 }), 3)
  T.eq(R.escortLevel(52.46, 100), 52); T.eq(R.escortLevel(52.5, 100), 53); T.eq(R.escortLevel(90, 80), 80, "never above the ceiling"); T.eq(R.escortLevel(0.2, 80), 1)
  local function seq(list) local i = 0; return function() i = i + 1; return list[i] end end
  local e = { { id = "a" }, { id = "b" }, { id = "c" } }
  local p = R.pickAlphas(e, 3, seq({ 0.5, 0.5, 0.0 }))
  T.eq(p[1].id, "b"); T.eq(p[2].id, "b", "each draw on its own: the same alpha twice when the dice say so"); T.eq(p[3].id, "a")
  local q = R.pickAlphas({ { id = "x" } }, 3, function() error("no draw with one alpha") end)
  T.eq(#q, 3); T.eq(q[3].id, "x", "one alpha: the same one, no draw")
  -- the turns: the waves of the plan only, each once
  local rec = { decided = "hit", bossWave = 2, alphaLast = 4, wave = 1, alphaPlan = { [2] = 1, [4] = 1 } }
  T.falsy(R.takeBossTurn(rec)); rec.wave = 2; T.truthy(R.takeBossTurn(rec)); T.falsy(R.takeBossTurn(rec), "a second fire of wave 2")
  rec.wave = 3; T.falsy(R.takeBossTurn(rec), "wave 3 has no alpha in the plan")
  rec.wave = 4; T.truthy(R.takeBossTurn(rec)); rec.wave = 5; T.falsy(R.takeBossTurn(rec))
  -- config and page
  T.eq(R.checkConfig({}).alphaChance, 0.20, "the alphas' own chance, 20% (PK, 2026-12-13)"); T.eq(R.checkConfig({ alphaChance = 2 }).alphaChance, 0.20)
  T.eq(R.WORLD_FIELDS[9].key, "alphaChancePercent"); T.eq(R.worldDefaults({}).alphaChancePercent, 20); T.eq(R.worldDefaults({ alphaChance = 0.4 }).alphaChancePercent, 40)
  T.eq(R.worldOverlay(BASE, R.worldClean({ alphaChancePercent = 25 }, R.worldDefaults(BASE))).alphaChance, 0.25)
  T.eq(R.WORLD_FIELDS[10].key, "alphasAnyRegion", "no alphaCount and alphaUpTo rows any more")
  T.eq(R.checkConfig({}).alphasAnyRegion, true, "any region by default (PK, 2026-12-07)"); T.eq(R.checkConfig({ alphasAnyRegion = false }).alphasAnyRegion, false)
  T.eq(R.worldDefaults({ alphasAnyRegion = false }).alphasAnyRegion, false); T.eq(R.worldOverlay(BASE, R.worldClean({ alphasAnyRegion = 0 }, R.worldDefaults(BASE))).alphasAnyRegion, false)
  T.eq(R.worldDefaults({ alphas = false }).alphaChancePercent, 0, "alphas = false reads 0%")
  local o = R.worldOverlay(BASE, R.worldClean({ alphaCount = 9, alphaUpTo = 0 }, R.worldDefaults(BASE)))
  T.eq(o.alphaCount, nil); T.eq(o.alphaUpTo, nil, "the old keys are not carried")
end)

T.test("W1 a world's values as the raid code reads them, and as a line of the log", function()
  local d = R.worldDefaults(BASE)
  local v = R.worldClean({ chanceStartPercent = 20, chanceStepPercent = 4, maxBossLevel = 60, requireBeaten = false, announce = true }, d)
  local o = R.worldOverlay(BASE, v)
  T.eq(o.chanceStart, 0.2); T.eq(o.chanceStep, 0.04); T.eq(o.maxLevel, 60); T.eq(o.requireBeaten, false); T.eq(o.announce, true)
  T.eq(R.worldOverlay({ minLevel = 30 }, R.worldClean({ maxBossLevel = 20 }, d)).maxLevel, 30, "the ceiling never goes under config.lua's floor")
  T.eq(R.worldLine(v), "boss chance after a boss raid 20%, 4% gained per raid, highest boss level 60, boss level bonus +0%, beaten bosses only Off, boss raid message On, boss raid cancel price 300%, random boss Off, alpha chance 20%, alphas from any region On, escort at your level On, enhanced raid chance 50%, enhanced raid size up to +100%, enhanced raid grows with the base Off, enhanced boss raids On, raiders fight back On, loot bonus +0%")
  local vr = R.worldClean({ randomBoss = true }, d)
  T.eq(R.worldOverlay(BASE, vr).bossChoice, "random", "On: bossChoice random"); T.eq(R.worldOverlay(BASE, v).bossChoice, "faction", "Off: faction")
  T.eq(R.worldOverlay(BASE, R.worldClean({}, R.worldDefaults({ bossChoice = "random" }))).bossChoice, "random", "a world that says nothing, over a random config")
  T.contains(R.worldLine(vr), "random boss On")
  T.eq(R.worldShow(R.WORLD_FIELDS[8], true), "On"); T.eq(R.worldShow(R.WORLD_FIELDS[8], false), "Off")
  T.eq(R.WORLD_FIELDS[8].key, "randomBoss"); T.eq(R.WORLD_FIELDS[8].kind, "switch")
  T.eq(R.worldOverlay(BASE, R.worldClean({ bossCancelPercent = 640 }, d)).bossCancelPercent, 640)
  T.eq(R.worldShow(R.WORLD_FIELDS[7], 640), "640%")
  T.eq(R.worldShow(R.WORLD_FIELDS[2], 0), "Off"); T.eq(R.worldShow(R.WORLD_FIELDS[1], 0), "0%", "only the gain per raid reads Off at 0")
  T.eq(#R.WORLD_FIELDS, 17)
  T.eq(R.WORLD_FIELDS[7].key, "bossCancelPercent"); T.eq(R.WORLD_FIELDS[7].min, 100); T.eq(R.WORLD_FIELDS[7].max, 1000); T.eq(R.WORLD_FIELDS[7].step, 10)
end)

T.test("Z2 config enhancedBoss: true by default, a boolean, anything else a note and the default", function()
  local c, notes = R.checkConfig({})
  T.eq(c.enhancedBoss, true); T.eq(#notes, 0)
  c, notes = R.checkConfig({ enhancedBoss = false }); T.eq(c.enhancedBoss, false); T.eq(#notes, 0)
  c, notes = R.checkConfig({ enhancedBoss = true }); T.eq(c.enhancedBoss, true); T.eq(#notes, 0)
  for _, bad in ipairs({ 0, 1, "false", "no", {} }) do
    c, notes = R.checkConfig({ enhancedBoss = bad })
    T.eq(c.enhancedBoss, true, "enhancedBoss " .. tostring(bad) .. ": the default, On"); T.eq(#notes, 1); T.contains(notes[1], "config enhancedBoss must be true or false, using true")
  end
  T.eq(R.checkConfig(cfgRaw).enhancedBoss, true, "the shipped config")
end)

T.test("Z2 the Enhanced boss raids row: the 15th, right after the growth row, On by default, read back, an old file without the key reads On", function()
  T.eq(R.WORLD_FIELDS[14].key, "raidGrowth"); T.eq(R.WORLD_FIELDS[15].key, "enhancedBoss"); T.eq(R.WORLD_FIELDS[16].key, "fightBack")
  T.eq(R.worldField("enhancedBoss").kind, "switch")
  local d = R.worldDefaults(BASE)
  T.eq(d.enhancedBoss, true, "On by default"); T.eq(R.worldDefaults({ enhancedBoss = false }).enhancedBoss, false, "config.lua's value is the page's")
  T.eq(R.worldDefaults({}).enhancedBoss, true)
  T.eq(R.worldOverlay(BASE, R.worldClean({ enhancedBoss = true }, d)).enhancedBoss, true)
  T.eq(R.worldOverlay(BASE, R.worldClean({ enhancedBoss = false }, d)).enhancedBoss, false)
  T.eq(R.worldClean({ enhancedBoss = 0 }, d).enhancedBoss, false); T.eq(R.worldClean({ enhancedBoss = 1 }, d).enhancedBoss, true)
  local text = R.worldsText({ [R.worldKey(WID)] = R.worldClean({ enhancedBoss = false }, d) })
  T.contains(text, "raidGrowth=0\nenhancedBoss=0\nfightBack=1\n")
  T.eq(R.parseWorlds(text)[R.worldKey(WID)].enhancedBoss, 0); T.eq(R.worldClean(R.parseWorlds(text)[R.worldKey(WID)], d).enhancedBoss, false)
  local old = R.parseWorlds("[" .. WID .. "]\nraidGrowth=0\nfightBack=0\n")[R.worldKey(WID)]
  T.eq(old.enhancedBoss, nil); T.eq(R.worldClean(old, d).enhancedBoss, true, "an old ini without the key: On")
  T.eq(R.worldShow(R.worldField("enhancedBoss"), false), "Off")
  T.contains(R.worldLine(R.worldClean({ enhancedBoss = false }, d)), "enhanced boss raids Off, raiders fight back")
end)

-- ================================================================ RB random boss: the pure rules

T.test("RB config bossChoice: faction (regional) by default and in the shipped file, random kept, any other value is refused with a note", function()
  T.eq(R.checkConfig(nil).bossChoice, "faction", "the default")
  T.eq(R.checkConfig(cfgRaw).bossChoice, "faction", "the shipped config")
  local f, fn = R.checkConfig({ bossChoice = "faction" })
  T.eq(f.bossChoice, "faction"); T.eq(#fn, 0)
  local r, rn = R.checkConfig({ bossChoice = "random" })
  T.eq(r.bossChoice, "random"); T.eq(#rn, 0)
  for _, bad in ipairs({ "regional", "Random", "", 3, true, {} }) do
    local c, n = R.checkConfig({ bossChoice = bad })
    T.eq(c.bossChoice, "faction", "a bad value falls back to the default: " .. tostring(bad))
    T.eq(#n, 1, "one note for " .. tostring(bad))
    T.contains(n[1], 'config bossChoice must be "faction" or "random", using "faction"')
  end
end)

local function kinds4(a, b) return { { id = a, otomo = "no", number = 2, level = 40 }, { id = b, otomo = "Pal1", number = 1, level = 40 } } end

T.test("RB member table: kinds read from the rows, empty kinds and bad numbers dropped, the first row of a group and wave wins", function()
  local t = R.memberTable({
    { group = "G1", wave = 1, kinds = { { id = "A", otomo = "no", number = 2, level = 10 }, { id = "no", otomo = "no", number = 0, level = 0 },
      { id = "B", otomo = "Pal", number = 1, level = 12 }, { id = "C", otomo = "no", number = 0, level = 5 }, { id = "?", otomo = "no", number = 3, level = 5 } } },
    { group = "G1", wave = 1, kinds = { { id = "Z", otomo = "no", number = 9, level = 99 } } },      -- the same wave of another biome
    { group = "G1", wave = 2, kinds = { { id = "no", otomo = "no", number = 0, level = 0 } } },     -- a row listing nobody
    { group = "G2", wave = 3.0, kinds = { { id = "D", otomo = "None", number = 4.0, level = 7 } } },
    { group = "G3", wave = 1 }, { group = 5, wave = 1, kinds = {} }, { group = "G4", wave = 0, kinds = { { id = "E", otomo = "no", number = 1 } } },
  })
  T.eq(#t.G1[1], 2, "kind A and kind B only"); T.eq(t.G1[1][1].id, "A"); T.eq(t.G1[1][1].number, 2); T.eq(t.G1[1][2].otomo, "Pal")
  T.eq(t.G1[2], nil, "a wave listing nobody has no entry")
  T.eq(t.G2[3][1].otomo, "no", "None reads as no otomo"); T.eq(math.type(t.G2[3][1].number), "integer")
  T.eq(t.G3, nil); T.eq(t.G4, nil)
  T.eq(next(R.memberTable(nil)), nil)
  -- the real table: the Ninja raid of rank 3, wave 1: five Male_Ninja01 of level 40; the Police have an otomo on each kind
  local real = {}
  for _, r in ipairs(rows) do
    local ks = {}
    for _, k in ipairs(r[4]) do ks[#ks + 1] = { id = k[1], otomo = k[2], number = k[3], level = k[4] } end
    real[#real + 1] = { group = r[2], wave = r[3], kinds = ks }
  end
  local rt = R.memberTable(real)
  T.eq(rt.Invader_Group_NPC_Grade3_Ninja[1][1].id, "Male_Ninja01"); T.eq(rt.Invader_Group_NPC_Grade3_Ninja[1][1].number, 5)
  T.eq(rt.Invader_Group_NPC_Police[1][1].otomo, "GuardianDog")
  T.eq(rt.Invader_Group_NPC_Police[3][4].otomo, "no", "a rocket launcher with no otomo, in kind D")
  T.eq(#rt.Invader_Group_NPC_Police[3], 5, "five kinds")
end)

T.test("RB target group: the Police have one, the others one per grade", function()
  T.eq(R.targetGroup("Police", 3), "Invader_Group_NPC_Police")
  T.eq(R.targetGroup("Police", nil), "Invader_Group_NPC_Police")
  T.eq(R.targetGroup("Labman", 3), "Invader_Group_NPC_Grade3_Labman")
  T.eq(R.targetGroup("Ninja", 5), "Invader_Group_NPC_Grade5_Ninja")
  T.eq(R.targetGroup("Ninja", nil), nil, "a grade is needed")
  T.eq(R.targetGroup("Bad Name", 2), nil)
end)

T.test("RB member table: the same wave, the target's last wave when it has fewer, the nearest lower wave when one has no row", function()
  local t = { G = { [1] = kinds4("a", "b"), [2] = kinds4("c", "d") }, H = { [1] = kinds4("e", "f"), [3] = kinds4("g", "h") } }
  local k, used = R.waveOf(t, "G", 1); T.eq(used, 1); T.eq(k[1].id, "a")
  k, used = R.waveOf(t, "G", 2); T.eq(used, 2); T.eq(k[1].id, "c")
  k, used = R.waveOf(t, "G", 3); T.eq(used, 2, "wave 3 of the raid, 2 waves in the target: the last"); T.eq(k[1].id, "c")
  k, used = R.waveOf(t, "G", 9); T.eq(used, 2)
  k, used = R.waveOf(t, "H", 2); T.eq(used, 1, "no row for wave 2: the nearest lower one"); T.eq(k[1].id, "e")
  T.eq(R.waveOf(t, "Nope", 1), nil); T.eq(R.waveOf(nil, "G", 1), nil)
end)

T.test("RB member table: the kinds spread by Number in order, then cycled or cut to the slots the incident already has", function()
  local flat = R.expandKinds(kinds4("a", "b"))
  T.eq(#flat, 3); T.eq(flat[1].id, "a"); T.eq(flat[2].id, "a"); T.eq(flat[3].id, "b"); T.eq(flat[3].otomo, "Pal1")
  local five = R.fillSlots(flat, 5)
  T.eq(#five, 5, "never more nor fewer than the incident's slots")
  local ids = {}
  for i, f in ipairs(five) do ids[i] = f.id end
  T.eq(table.concat(ids, ","), "a,a,b,a,a", "cycled from the start")
  T.eq(#R.fillSlots(flat, 2), 2, "cut when the list is longer"); T.eq(R.fillSlots(flat, 2)[2].id, "a")
  T.eq(#R.fillSlots({}, 4), 0); T.eq(#R.fillSlots(flat, 0), 0)
  local plan = R.turnPlan({ G = { [1] = kinds4("a", "b") } }, "G", 1, 7)
  T.eq(#plan.slots, 7); T.eq(plan.kinds, 3); T.eq(plan.wave, 1); T.eq(plan.slots[7].id, "a")
  local no, why = R.turnPlan({ G = {} }, "G", 1, 7)
  T.eq(no, nil); T.contains(why, "G has no member rows")
  T.contains(select(2, R.turnPlan(nil, "G", 1, 7)), "were not read")
end)

T.test("RB member table: for a raid with no grade the grade of the target whose LevelMin_A is closest to member 1, the lower on a tie", function()
  local t = {}
  for g, lv in ipairs({ 20, 30, 40, 50, 60 }) do t["Invader_Group_NPC_Grade" .. g .. "_Hunter"] = { [1] = { { id = "x" .. g, otomo = "no", number = 1, level = lv } } } end
  T.eq(R.pickGrade(t, "Hunter", 80, 1), 5)
  T.eq(R.pickGrade(t, "Hunter", 1, 1), 1)
  T.eq(R.pickGrade(t, "Hunter", 44, 1), 3, "44 is nearer to 40 than to 50")
  T.eq(R.pickGrade(t, "Hunter", 45, 1), 3, "a tie goes to the lower grade")
  T.eq(R.pickGrade(t, "Hunter", 46, 1), 4)
  local no, why = R.pickGrade(t, "Ninja", 45, 1)
  T.eq(no, nil); T.contains(why, "no grade of Ninja")
  T.eq(R.pickGrade(t, "Hunter", nil, 1), nil)
  -- the real table, at the wave asked for
  local real = {}
  for _, r in ipairs(rows) do
    local ks = {}
    for _, k in ipairs(r[4]) do ks[#ks + 1] = { id = k[1], otomo = k[2], number = k[3], level = k[4] } end
    real[#real + 1] = { group = r[2], wave = r[3], kinds = ks }
  end
  local rt = R.memberTable(real)
  T.eq(R.pickGrade(rt, "Labman", 80, 1), 5); T.eq(R.pickGrade(rt, "Labman", 45, 2), 4); T.eq(R.pickGrade(rt, "Hunter", 12, 1), 1)
end)

T.test("RB draw: one of n things by a draw in [0, 1)", function()
  T.eq(R.pickIndex(0.0, 3), 1); T.eq(R.pickIndex(0.3333, 3), 1); T.eq(R.pickIndex(0.34, 3), 2); T.eq(R.pickIndex(0.67, 3), 3)
  T.eq(R.pickIndex(0.999999, 3), 3); T.eq(R.pickIndex(1.0, 3), 3, "never past n"); T.eq(R.pickIndex(-1, 3), 1); T.eq(R.pickIndex(nil, 3), 1)
  T.eq(R.pickIndex(0.7, 1), 1)
end)


-- ================================================================ AB alpha bosses of a raid of Pals

local lootRaw = dofile(mod .. "/loot.lua")
local alphaRaw = dofile(mod .. "/alphas.lua")
local function everything() return true end

T.test("AB data: alphas.lua holds the 91 placed alphas, each id with its spawner once, levels whole, ranges at their lower end", function()
  T.eq(#alphaRaw, 91)
  local seen, byId, spawners = {}, {}, {}
  for i, a in ipairs(alphaRaw) do
    T.truthy(R.validId(a.id) and a.id:lower():find("^boss_"), "id " .. i)   -- one id is spelled Boss_Anubis by the game
    T.truthy(R.validId(a.spawner), "spawner " .. i)
    T.truthy(R.validDisplayName(a.name), "name " .. i .. " " .. tostring(a.name))
    T.eq(math.type(a.level), "integer", "level " .. i)
    T.truthy(a.level >= 1 and a.level <= 100, "level range " .. a.level)
    T.falsy(seen[a.id .. "|" .. a.spawner], "id and spawner once: " .. a.id)
    seen[a.id .. "|" .. a.spawner] = true
    byId[a.id] = a
    spawners[a.spawner] = (spawners[a.spawner] or 0) + 1
  end
  T.eq(byId.BOSS_IceNarwhal.name, "Whalaska")
  T.eq(byId.BOSS_PoseidonOrca.name, "Neptilius")
  T.eq(byId.BOSS_Umihebi.name, "Jormuntide")
  T.eq(byId.BOSS_IceNarwhal_Fire.name, "Whalaska Ignis")
  local twos = 0
  for _, n in pairs(spawners) do if n == 2 then twos = twos + 1 end end
  T.eq(twos, 2, "two spawners hold two alphas")
  T.eq(spawners["81_2_dessert_FBOSS_2"], 2, "Paladius and Necromus share a spawner")
  T.eq(byId.BOSS_DarkScorpion.level, 44)
end)

T.test("AB data: the ids are checked against the monster table: an unknown id is dropped with one note, never the table", function()
  local small = {
    { id = "BOSS_A", name = "Aa", level = 30, spawner = "sp_a" },
    { id = "BOSS_B", name = "Bb", level = 40, spawner = "sp_b" },
    { id = "BOSS_C", name = "Cc", level = 50, spawner = "sp_c" },
  }
  local list, notes, info = R.checkAlphas(small, function(id) return id ~= "BOSS_B" end, {})
  T.eq(#list, 2)
  T.eq(list[1].id, "BOSS_A"); T.eq(list[2].id, "BOSS_C")
  T.eq(list[1].key, "sp_a")
  T.eq(#notes, 1)
  T.contains(notes[1], "1 alpha(s) dropped: not a row of the monster character table (BOSS_B)")
  T.eq(info.total, 3); T.eq(info.unknown, 1)
  -- every id of the shipped table against a table that knows none: one line, not 91
  local l2, n2 = R.checkAlphas(alphaRaw, function() return false end, {})
  T.eq(#l2, 0); T.eq(#n2, 1)
  T.contains(n2[1], "91 alpha(s) dropped"); T.contains(n2[1], "and 83 more")
  -- a table that cannot be read keeps nothing
  local l3, n3 = R.checkAlphas(small, function() return nil end, {})
  T.eq(#l3, 0)
  T.contains(n3[1], "3 alpha(s) dropped: the monster character table cannot be read")
  -- not a list, a bad entry, a repeat, a name that cannot be announced
  local l4, n4 = R.checkAlphas("x", everything, {})
  T.eq(#l4, 0); T.contains(n4[1], "alphas.lua does not return a list")
  local l5, n5, i5 = R.checkAlphas({ { id = "bad id", name = "X", level = 30, spawner = "s" }, { id = "BOSS_A", name = "A<b>", level = 30, spawner = "sp_a" },
    { id = "BOSS_A", name = "A", level = 30, spawner = "SP_A" }, { id = "BOSS_D", name = "D", level = 0, spawner = "sp_d" } }, everything, {})
  T.eq(#l5, 1); T.eq(l5[1].name, "BOSS_A", "an unusable name falls back to the id")
  T.eq(i5.bad, 3)
  T.contains(table.concat(n5, "\n"), "alpha entry 1 dropped")
  T.contains(table.concat(n5, "\n"), "listed twice")
  T.contains(table.concat(n5, "\n"), "alpha entry 4 dropped")
  -- a level written as a float is a whole number all the same; a fraction is not
  local l6 = R.checkAlphas({ { id = "BOSS_A", name = "A", level = 44.0, spawner = "s" }, { id = "BOSS_B", name = "B", level = 44.5, spawner = "t" } }, everything, {})
  T.eq(#l6, 1)
end)

T.test("AB data: an excluded id never comes, case does not matter, an excluded id that is not in the table is said", function()
  local small = { { id = "BOSS_IceNarwhal", name = "Whalaska", level = 55, spawner = "sea" }, { id = "BOSS_Land", name = "Land", level = 30, spawner = "dry" } }
  local list, notes, info = R.checkAlphas(small, everything, { boss_icenarwhal = true, boss_gone = true })
  T.eq(#list, 1); T.eq(list[1].id, "BOSS_Land")
  T.eq(info.excluded, 1)
  T.eq(#notes, 1); T.contains(notes[1], "config alphaExclude boss_gone is not an alpha of alphas.lua")
  local cfg = R.checkConfig(cfgRaw)
  local l2, _, i2 = R.checkAlphas(alphaRaw, everything, cfg.alphaExcludeSet)
  T.eq(i2.excluded, 4, "the shipped config leaves out the four swimmers")
  T.eq(#l2, 87)
  for _, a in ipairs(l2) do
    T.truthy(a.id ~= "BOSS_IceNarwhal" and a.id ~= "BOSS_IceNarwhal_Fire" and a.id ~= "BOSS_PoseidonOrca" and a.id ~= "BOSS_Umihebi", a.id)
  end
end)

T.test("AB config: alphas is on by default, false switches it off, the swimmers are excluded by default, bad values are said", function()
  local cfg, notes = R.checkConfig({})
  T.eq(cfg.alphas, true)
  T.eq(table.concat(cfg.alphaExclude, ","), "BOSS_IceNarwhal,BOSS_IceNarwhal_Fire,BOSS_PoseidonOrca,BOSS_Umihebi")
  T.eq(#notes, 0)
  local shipped = R.checkConfig(cfgRaw)
  T.eq(shipped.alphas, true)
  T.eq(table.concat(shipped.alphaExclude, ","), "BOSS_IceNarwhal,BOSS_IceNarwhal_Fire,BOSS_PoseidonOrca,BOSS_Umihebi")
  T.eq(R.checkConfig({ alphas = false }).alphas, false)
  local c2, n2 = R.checkConfig({ alphas = "yes" })
  T.eq(c2.alphas, true); T.contains(n2[1], "config alphas must be true or false, using true")
  -- an own list replaces the default; an empty one excludes none
  local c3 = R.checkConfig({ alphaExclude = { "BOSS_Suzaku", "boss_suzaku", "BOSS_Anubis" } })
  T.eq(table.concat(c3.alphaExclude, ","), "BOSS_Suzaku,BOSS_Anubis", "a repeat in another case is one entry")
  T.truthy(c3.alphaExcludeSet.boss_suzaku and c3.alphaExcludeSet.boss_anubis)
  T.falsy(c3.alphaExcludeSet.boss_icenarwhal)
  T.eq(#R.checkConfig({ alphaExclude = {} }).alphaExclude, 0)
  local c4, n4 = R.checkConfig({ alphaExclude = "BOSS_Suzaku" })
  T.eq(#c4.alphaExclude, 4, "not a list: the default"); T.contains(n4[1], "config alphaExclude must be a list of boss ids")
  local c5, n5 = R.checkConfig({ alphaExclude = { "BOSS_Suzaku", "bad id", 7 } })
  T.eq(#c5.alphaExclude, 1)
  T.eq(#n5, 2); T.contains(n5[1], "config alphaExclude entry 2 ignored")
end)

local function alist()
  local list = R.checkAlphas({
    { id = "BOSS_One", name = "One", level = 30, spawner = "sp_one" },
    { id = "BOSS_Two", name = "Two", level = 52, spawner = "SP_Shared" },
    { id = "BOSS_Three", name = "Three", level = 60, spawner = "sp_three" },
    { id = "BOSS_Five", name = "Five", level = 45, spawner = "sp_shared" },
  }, everything, {})
  return list
end
local function ids(list) local t = {}; for _, a in ipairs(list or {}) do t[#t + 1] = a.id end; return table.concat(t, ",") end
local function gate(keys, unreadable)
  local set = {}
  for _, k in ipairs(keys) do set[R.normKey(k)] = true end
  return { keys = set, unreadable = unreadable or false }
end

T.test("AB eligibility: an alpha qualifies when its map level is at or below the boss level", function()
  local list = alist()
  local state, got, c = R.alphaEligible(list, 52, false, nil, "no boss")
  T.eq(state, "yes"); T.eq(ids(got), "BOSS_One,BOSS_Two,BOSS_Five", "52 reaches 52, never 60")
  T.eq(c.above, 1)
  T.eq((R.alphaEligible(list, 29, false, nil, "no boss")), "no", "29 reaches none")
  T.eq(ids(select(2, R.alphaEligible(list, 30, false, nil, "no boss"))), "BOSS_One", "a level equal to the boss level qualifies")
  T.eq(ids(select(2, R.alphaEligible(list, 100, false, nil, "no boss"))), "BOSS_One,BOSS_Two,BOSS_Three,BOSS_Five")
  T.eq((R.alphaEligible(list, nil, false, nil, "no boss")), "pending", "no level yet")
end)

T.test("AB eligibility: the gate is the alpha's spawner among the keys set true, any case, a shared spawner unlocks both", function()
  local list = alist()
  local state, got, c = R.alphaEligible(list, 100, true, gate({ "SP_ONE" }), "no boss")
  T.eq(state, "yes"); T.eq(ids(got), "BOSS_One")
  T.eq(c.notBeaten, 3)
  T.eq(ids(select(2, R.alphaEligible(list, 100, true, gate({ "Sp_Shared" }), "no boss"))), "BOSS_Two,BOSS_Five", "one key, both alphas of the spawner")
  T.eq((R.alphaEligible(list, 40, true, gate({ "sp_shared", "sp_three" }), "no boss")), "no", "the level still applies: only One reaches 40, and its spawner is not beaten")
end)

T.test("AB eligibility: no gate answer waits, a gate with no key is a no, a level nobody reaches is a no whatever the gate", function()
  local list = alist()
  local s, g2, c2 = R.alphaEligible(list, 100, true, gate({}), "no boss")
  T.eq(s, "no"); T.eq(g2, nil); T.eq(c2.notBeaten, 4)
  T.eq((R.alphaEligible(list, 100, true, nil, "no boss")), "pending", "the gate is not read yet")
  T.eq((R.alphaEligible(list, 10, true, nil, "no boss")), "no", "no alpha reaches the level: the gate does not matter")
  T.eq(ids(select(2, R.alphaEligible(list, 100, true, gate({ "BOSS_BATTLE_NAME_sp_one" }), "no boss"))), "BOSS_One", "the game's prefix is dropped as for towers")
end)

T.test("AB eligibility: a gate that cannot be read follows gateUnreadable, and a key that was read stands either way", function()
  local list = alist()
  local s, got, c = R.alphaEligible(list, 100, true, gate({}, true), "no boss")
  T.eq(s, "no"); T.eq(c.unreadable, 4); T.eq(c.notBeaten, 0)
  local s2, g2, _, guessed = R.alphaEligible(list, 100, true, gate({}, true), "boss")
  T.eq(s2, "yes"); T.eq(#g2, 4); T.eq(guessed, true)
  local s3, g3 = R.alphaEligible(list, 100, true, gate({ "sp_one" }, true), "no boss")
  T.eq(s3, "yes"); T.eq(ids(g3), "BOSS_One", "a yes stands while another member cannot be read")
  local s4, g4 = R.alphaEligible(list, 100, false, gate({}, true), "no boss")
  T.eq(s4, "yes"); T.eq(#g4, 4, "the gate off: nothing is read")
end)

T.test("AB wave: the wave that takes the boss is the alpha wave, else the raid's last, else unknown", function()
  T.eq(R.alphaWave(5), 4); T.eq(R.alphaWave(4), 4); T.eq(R.alphaWave(2), 2); T.eq(R.alphaWave(nil), nil)
  T.eq(R.bossWaveOf({ total = 5, bossWave = 4 }), 4, "an alpha raid: its own wave")
  T.eq(R.bossWaveOf({ total = 5 }), 5, "a tower raid: its last")
  T.eq(R.bossWaveOf({}), nil, "no total read: no boss wave")
end)

T.test("AB placement: an alpha raid takes its alpha at wave 4 or at its last wave when the group is shorter, never at wave 5", function()
  T.eq(R.ALPHA_LAST_WAVE, 4)
  local function turns(total)
    local rec = { decided = "hit", placed = false, total = total, bossWave = R.alphaWave(total), wave = 0 }
    local at
    for wave = 1, total do rec.wave = wave; if R.takeBossTurn(rec) then at = at and (at .. "+" .. wave) or wave end end
    return tostring(at)
  end
  T.eq(turns(1), "1"); T.eq(turns(2), "2"); T.eq(turns(3), "3"); T.eq(turns(4), "4"); T.eq(turns(5), "4", "a 5-wave group: wave 4, once")
  -- a tower raid has no bossWave: its last wave, as before
  local tower = { decided = "hit", placed = false, total = 5, wave = 4 }
  T.falsy(R.takeBossTurn(tower)); tower.wave = 5; T.truthy(R.takeBossTurn(tower)); T.falsy(R.takeBossTurn(tower), "once")
end)

T.test("AB announcement: there is no text for an alpha raid, it is a surprise", function()
  T.eq(R.alphaAnnounceText, nil)
end)

T.test("AB loot: loot.lua holds no alpha table any more; an alpha's bonus is its own map drop again (PK 2026-12-06)", function()
  T.eq(lootRaw.alpha, nil)
  -- the plan from the game's drop rows: rate-0 lines go, an unknown item goes with a note, rows sorted by level
  local rows = {
    { id = "BOSS_A", level = 70, lines = { { item = "PalCrystal_Ex", rate = 100.0, min = 6, max = 8 } } },
    { id = "BOSS_A", level = 0, lines = { { item = "PalCrystal_Ex", rate = 100.0, min = 3, max = 5 }, { item = "PalItem_ToSell_01", rate = 100.0, min = 3, max = 5 },
      { item = "Meat", rate = 0.0, min = 1, max = 1 }, { item = "Blueprint_X_5", rate = 3.0, min = 1, max = 1 } } },
    { id = "BOSS_B", level = 0, lines = { { item = "NoSuchItem", rate = 100.0, min = 1, max = 1 }, { item = "PalItem_ToSell_05", rate = 100.0, min = 4, max = 6 } } },
    { id = "BOSS_C", level = 0, lines = { { item = "Meat", rate = 0.0, min = 1, max = 1 } } },
  }
  local plan, notes = R.alphaDropPlan(rows, function(id) return id ~= "NoSuchItem" end)
  T.eq(#notes, 1); T.contains(notes[1], "alpha drop of BOSS_B: item NoSuchItem is not a row of the item table, left out")
  T.eq(plan.lines, 1 + 3 + 1, "rate 0 and unknown items left out")
  T.eq(plan.byId.BOSS_C, nil, "a row with nothing live gives nothing")
  T.eq(plan.byId.BOSS_A[1].level, 0); T.eq(plan.byId.BOSS_A[2].level, 70)
  -- the row for a level: the highest at or below it, else the lowest
  T.eq(R.dropFor(plan, "BOSS_A", 65).level, 0); T.eq(R.dropFor(plan, "BOSS_A", 70).level, 70); T.eq(R.dropFor(plan, "BOSS_A", 99).level, 70)
  T.eq(R.dropFor(plan, "BOSS_A", nil).level, 0); T.eq(R.dropFor(plan, "BOSS_Z", 50), nil)
  -- one roll: each line on its own chance, the count between min and max
  local lo = R.rollDrop(R.dropFor(plan, "BOSS_A", 50), function() return 0 end)
  T.eq(R.lootText(lo), "PalCrystal_Ex x3, PalItem_ToSell_01 x3, Blueprint_X_5 x1", "a draw of 0 hits the 3% line too")
  local hi = R.rollDrop(R.dropFor(plan, "BOSS_A", 50), function() return 0.9999 end)
  T.eq(R.lootText(hi), "PalCrystal_Ex x5, PalItem_ToSell_01 x5", "the 3% line misses, the sure lines take their max")
  T.eq(R.lootText(R.rollDrop(nil, function() return 0 end)), "")
end)

-- ================================================================ NP (was NG) the negotiator and the cancel price

T.test("NP config: bossCancelPercent is a whole number from 100 to 1000, default 300; negotiator is on (default) or off, an old \"pals off\" falls back to on with a note; an old waveChange line is ignored silently", function()
  local c, notes = R.checkConfig({})
  T.eq(c.bossCancelPercent, 300); T.eq(c.negotiator, "on"); T.eq(c.waveChange, nil); T.eq(#notes, 0)
  T.eq(R.checkConfig({ bossCancelPercent = 100 }).bossCancelPercent, 100); T.eq(R.checkConfig({ bossCancelPercent = 1000 }).bossCancelPercent, 1000)
  T.eq(R.checkConfig({ bossCancelPercent = 450.9 }).bossCancelPercent, 450, "rounded down to a whole number")
  local low, n1 = R.checkConfig({ bossCancelPercent = 99 }); T.eq(low.bossCancelPercent, 300); T.contains(n1[1], "bossCancelPercent must be a number from 100 to 1000")
  T.eq(R.checkConfig({ bossCancelPercent = 1001 }).bossCancelPercent, 300); T.eq(R.checkConfig({ bossCancelPercent = "300" }).bossCancelPercent, 300)
  T.eq(R.checkConfig({ bossCancelPercent = 0 / 0 }).bossCancelPercent, 300)
  for _, v in ipairs({ "on", "off" }) do
    local ok, okNotes = R.checkConfig({ negotiator = v }); T.eq(ok.negotiator, v); T.eq(#okNotes, 0)
  end
  local old, nOld = R.checkConfig({ negotiator = "pals off" })
  T.eq(old.negotiator, "on"); T.eq(#nOld, 1); T.contains(nOld[1], 'negotiator "pals off" is gone'); T.contains(nOld[1], 'using "on"')
  local bad, n2 = R.checkConfig({ negotiator = "never" })
  T.eq(bad.negotiator, "on"); T.contains(n2[1], 'negotiator must be "on" or "off", using "on"')
  T.eq(R.checkConfig({ negotiator = true }).negotiator, "on")
  -- the removed waveChange line (an old config.lua still has it): no field, no note, whatever its value
  for _, v in ipairs({ true, false, "yes" }) do
    local w, n3 = R.checkConfig({ waveChange = v }); T.eq(w.waveChange, nil); T.eq(#n3, 0)
  end
end)

T.test("NP price: floor(old * percent / 100), whole numbers, never below the game's price", function()
  T.eq(R.cancelPrice(5000, 300), 15000); T.eq(R.cancelPrice(40000, 1000), 400000); T.eq(R.cancelPrice(5000, 100), 5000)
  T.eq(R.cancelPrice(501, 150), 751, "rounded down"); T.eq(R.cancelPrice(1, 150), 1)
  T.eq(math.type(R.cancelPrice(5000, 300)), "integer")
  T.eq(R.cancelPrice(5000, 99), nil); T.eq(R.cancelPrice(5000.5, 300), nil); T.eq(R.cancelPrice(-1, 300), nil); T.eq(R.cancelPrice(nil, 300), nil)
end)

T.test("NP leave: off sends him away as soon as he stands, on never; the raid's kind plays no part", function()
  T.eq(R.negotiatorLeaves("off"), true); T.eq(R.negotiatorLeaves("on"), false)
  T.eq(R.negotiatorLeaves("pals off"), false, "the removed value never sends him away")
  T.eq(R.negotiatorLeaves("off", "humans"), true); T.eq(R.negotiatorLeaves("on", "pals"), false)
end)

T.test("takeBossTurn: a tower raid takes the boss in the group's last wave, an alpha raid in its own wave; the mod has no wave plan", function()
  T.eq(R.wavePlan, nil, "no function plans or writes a raid's wave count")
  local rec = { decided = "hit", placed = false, total = 4, wave = 3 }
  T.falsy(R.takeBossTurn(rec), "not before the game's last wave"); rec.wave = 4; T.truthy(R.takeBossTurn(rec)); T.falsy(R.takeBossTurn(rec), "once")
  local alpha = { decided = "hit", placed = false, total = 5, bossWave = R.ALPHA_LAST_WAVE, wave = 3 }
  T.falsy(R.takeBossTurn(alpha)); alpha.wave = R.ALPHA_LAST_WAVE; T.truthy(R.takeBossTurn(alpha))
end)

T.test("RB title rows: each group's wave-1 row, whatever the order the table lists them in", function()
  local L, N = "Invader_Group_NPC_Grade3_Labman", "Invader_Group_NPC_Grade3_Ninja"
  local t = R.firstRows({
    { name = "114", group = L, wave = 3 }, { name = "112", group = L, wave = 1 }, { name = "112b", group = L, wave = 1 },
    { name = "140", group = N, wave = 2 }, { group = "G", wave = 1 }, { name = "", group = "H", wave = 1 },
  })
  T.eq(t[L], "112", "the first wave-1 row, not the first row read")
  T.eq(t[N], nil, "a group with no wave-1 row has none")
  T.eq(t.G, nil); T.eq(t.H, nil, "a row with no name is skipped")
  T.eq(next(R.firstRows(nil)), nil)
end)

-- ================================================================ more raiders per wave (raidSize, raidGrowth), 2026-12-13

T.test("Z1 the growth factor of the raid's level: x1 up to 20, 1.5 at 35, 2 at 50, 3 from 80, nothing known: x1", function()
  T.eq(R.raidFactor(1), 1.0); T.eq(R.raidFactor(20), 1.0); T.eq(R.raidFactor(35), 1.5); T.eq(R.raidFactor(50), 2.0)
  T.eq(R.raidFactor(65), 2.5); T.eq(R.raidFactor(80), 3.0); T.eq(R.raidFactor(120), 3.0, "never above x3")
  T.eq(R.raidFactor(27.5), 1.25, "an average that is not whole")
  T.eq(R.raidFactor(nil), 1.0); T.eq(R.raidFactor("39"), 1.0); T.eq(R.raidFactor(0 / 0), 1.0)
end)

T.test("Z1 the target of a wave: round(n x m x factor), never below the game's n, never above 40", function()
  local function t(...) local a, b, c = R.raidTarget(...); return a, b, c end
  T.eq((t(7, 1.0, false, 39)), 7, "m 1: the game's own wave")
  T.eq((t(7, 1.0, false, 80)), 7, "no growth asked: the level does not count")
  local n, f = t(7, 2.0, false, 80); T.eq(n, 14); T.eq(f, 1.0, "growth off: the factor reads 1")
  T.eq((t(7, 1.5, false)), 11, "10.5 rounds up"); T.eq((t(5, 1.25, false)), 6, "6.25 rounds down"); T.eq((t(5, 1.5, false)), 8, "7.5 rounds up")
  T.eq((t(7, 4.0, false)), 28)
  T.eq(math.type((t(7, 2.0, false))), "integer")
  n, f = t(7, 1.0, true, 35); T.eq(n, 11); T.eq(f, 1.5, "growth alone: 7 x 1.5 = 10.5")
  n, f = t(9, 1.0, true, 50); T.eq(n, 18); T.eq(f, 2.0)
  n, f = t(9, 1.0, true, 20); T.eq(n, 9); T.eq(f, 1.0, "level 20: no growth")
  n, f = t(9, 1.0, true, 5); T.eq(n, 9); T.eq(f, 1.0, "below 20: never fewer")
  T.eq((t(9, 2.0, true, 50)), 36, "both: 9 x 2 x 2")
  local cut, _, capped = t(9, 4.0, true, 80)
  T.eq(cut, 40, "9 x 4 x 3 = 108, cut to 40"); T.eq(capped, true, "and it says so")
  cut, _, capped = t(10, 4.0, false); T.eq(cut, 40); T.eq(capped, false, "exactly 40 is not a cut")
  T.eq((t(7, 1.0, true, nil)), 7, "a level that cannot be read: no growth")
  T.eq((t(45, 4.0, false)), 45, "a wave the game made larger than the cap is left alone")
  local same, _, c2 = t(45, 4.0, false); T.eq(same, 45); T.eq(c2, false)
  T.eq((t(7, nil, false)), 7); T.eq((t(7, 0.5, false)), 7, "below 1 never shrinks a wave")
  T.eq((t(0, 2.0, false)), 0, "an empty wave stays empty")
  T.eq(R.RAID_CAP, 40)
  T.eq(R.growSource(5, 1), 1); T.eq(R.growSource(5, 5), 5); T.eq(R.growSource(5, 6), 1); T.eq(R.growSource(5, 12), 2)
  T.eq(R.growSource(1, 7), 1)
end)

T.test("Z1 the size roll: once, uniform from +50 up to the maximum, never under 50, never over 300", function()
  local function roll(max, r) return R.rollExtra(max, function() return r end) end
  T.eq(roll(100, 0.0), 50, "the floor is +50%"); T.eq(roll(100, 0.999999), 100, "the maximum is honoured"); T.eq(roll(300, 0.999999), 300)
  T.eq(roll(100, 0.5), 75, "uniform over 50..100 (51 values): the middle"); T.eq(roll(50, 0.7), 50, "max 50: always +50")
  T.eq(roll(10, 0.999), 50, "a maximum under 50 reads 50"); T.eq(roll(900, 0.999999), 300, "never over +300"); T.eq(roll(nil, 0.999999), 100, "nothing known: the default")
  T.eq(math.type(roll(100, 0.3)), "integer")
  local lo, hi = 1e9, -1e9
  for i = 0, 999 do local v = roll(300, i / 1000); if v < lo then lo = v end; if v > hi then hi = v end end
  T.eq(lo, 50); T.eq(hi, 300)
  T.eq(R.sizeMultiplier(50), 1.5); T.eq(R.sizeMultiplier(100), 2.0); T.eq(R.sizeMultiplier(300), 4.0)
  T.eq(R.SIZE_MIN, 50); T.eq(R.SIZE_MAX, 300)
end)

T.test("Z1 the alphas follow the size by chance: floor(m x growth) and one more with the probability of the rest, 1 to 4, one draw", function()
  local function pin(r) return function() return r end end
  local function noDraw() error("no draw expected") end
  local function cnt(m, g, r) return (R.alphaCountFor(m, g, r)) end
  T.eq(cnt(1.5, 1.0, pin(0.4)), 2, "x1.5 with roll 0.4: the second alpha comes"); T.eq(cnt(1.5, 1.0, pin(0.6)), 1, "roll 0.6: only one")
  T.eq(cnt(1.5, 1.0, pin(0.5)), 1, "the roll must fall below the chance"); T.eq(cnt(1.5, 1.0, pin(0.0)), 2)
  T.eq(cnt(1.7, 1.0, pin(0.69)), 2); T.eq(cnt(1.7, 1.0, pin(0.71)), 1, "x1.7: 70%")
  T.eq(cnt(2.0, 1.0, noDraw), 2, "x2.0: exactly two, no roll"); T.eq(cnt(2.0, 1.0, pin(0.999)), 2); T.eq(cnt(2.0, 1.0, pin(0.0)), 2, "whatever the roll")
  T.eq(cnt(4.0, 1.0, noDraw), 4, "x4.0: four, no roll"); T.eq(cnt(4.0, 3.0, noDraw), 4, "never over 4, no roll")
  T.eq(cnt(2.0, 1.5, noDraw), 3, "x2 with the growth of 1.5 is 3.0: exactly three")
  T.eq(cnt(2.5, 1.0, pin(0.4)), 3, "x2.5: two, and 50% for a third"); T.eq(cnt(2.5, 1.0, pin(0.6)), 2)
  T.eq(cnt(3.5, 1.0, pin(0.4)), 4); T.eq(cnt(3.5, 1.0, pin(0.6)), 3)
  T.eq(cnt(3.9, 1.0, pin(0.89)), 4, "x3.9: 90% for the fourth"); T.eq(cnt(3.9, 1.0, pin(0.91)), 3)
  T.eq(cnt(4.5, 1.0, noDraw), 4, "x4.5 is cut at 4, no roll")
  T.eq(cnt(1.0, 1.0, noDraw), 1, "no size: one, no roll"); T.eq(cnt(0.2, 1.0, noDraw), 1, "at least one"); T.eq(cnt(nil, nil, noDraw), 1)
  T.eq(math.type(cnt(1.5, 1.0, pin(0.4))), "integer"); T.eq(math.type(cnt(3.0, 1.0, noDraw)), "integer")
  local calls = 0
  local n, info = R.alphaCountFor(1.7, 1.0, function() calls = calls + 1; return 0.42 end)
  T.eq(calls, 1, "one draw"); T.eq(n, 2); T.eq(info.base, 1); T.eq(info.roll, 0.42); T.truthy(math.abs(info.chance - 0.7) < 1e-9); T.truthy(math.abs(info.x - 1.7) < 1e-9)
  local _, whole = R.alphaCountFor(2.0, 1.0, noDraw)
  T.eq(whole.roll, nil, "a whole number: no roll on the line")
  T.eq(R.growthFactor(false, 80), 1.0, "growth off: x1"); T.eq(R.growthFactor(true, 80), 3.0); T.eq(R.growthFactor(true, nil), 1.0, "no wave read: x1")
end)

T.test("Z1 config enhancedChance, raidSizeMax and raidGrowth: 0.50, 100 and false by default, a chance 0 to 1, a whole number 50 to 300 (0 for none), a boolean, with notes", function()
  local c, notes = R.checkConfig({})
  T.eq(c.enhancedChance, 0.5); T.eq(c.raidSizeMax, 100); T.eq(c.raidGrowth, false); T.eq(c.alphaChance, 0.2); T.eq(#notes, 0)
  c, notes = R.checkConfig({ enhancedChance = 0.4, raidSizeMax = 250, raidGrowth = true })
  T.eq(c.enhancedChance, 0.4); T.eq(c.raidSizeMax, 250); T.eq(c.raidGrowth, true); T.eq(#notes, 0)
  T.eq(R.checkConfig({ enhancedChance = 0 }).enhancedChance, 0, "0: never by chance"); T.eq(R.checkConfig({ enhancedChance = 1 }).enhancedChance, 1)
  for _, bad in ipairs({ -0.1, 1.5, 15, "0.2", true, 0 / 0 }) do
    c, notes = R.checkConfig({ enhancedChance = bad })
    T.eq(c.enhancedChance, 0.5, "enhancedChance " .. tostring(bad) .. ": the default"); T.truthy(#notes > 0 and notes[1]:find("enhancedChance", 1, true), "and a note names it")
  end
  T.eq(R.checkConfig({ raidSizeMax = 50 }).raidSizeMax, 50); T.eq(R.checkConfig({ raidSizeMax = 300 }).raidSizeMax, 300)
  T.eq(R.checkConfig({ raidSizeMax = 0 }).raidSizeMax, 0, "0: no raid is enhanced, config.lua only")
  for _, bad in ipairs({ 49, 301, 1, -100, "200", true, 1 / 0, 0 / 0 }) do
    c, notes = R.checkConfig({ raidSizeMax = bad })
    T.eq(c.raidSizeMax, 100, "raidSizeMax " .. tostring(bad) .. ": the default"); T.truthy(#notes > 0 and notes[1]:find("raidSizeMax", 1, true), "and a note names it")
  end
  c, notes = R.checkConfig({ raidSizeMax = 150.5 }); T.eq(c.raidSizeMax, 150, "a fraction is cut to a whole number"); T.eq(math.type(c.raidSizeMax), "integer")
  for _, bad in ipairs({ 1, "yes", {} }) do
    c, notes = R.checkConfig({ raidGrowth = bad })
    T.eq(c.raidGrowth, false, "raidGrowth " .. tostring(bad) .. ": off"); T.contains(notes[1], "config raidGrowth must be true or false, using false")
  end
  T.eq(R.checkConfig({ raidGrowth = false }).raidGrowth, false)
  -- the old keys: one note each, ignored, never an error
  c, notes = R.checkConfig({ raidSize = 200, alphaCount = 3, alphaUpTo = false })
  T.eq(#notes, 3); T.eq(c.raidSizeMax, 100); T.eq(c.alphaCount, nil); T.eq(c.alphaUpTo, nil); T.eq(c.raidSize, nil)
  local text = table.concat(notes, "\n")
  T.contains(text, "config alphaCount is gone, ignored"); T.contains(text, "config alphaUpTo is gone, ignored"); T.contains(text, "config raidSize is gone, ignored: use raidSizeMax")
  T.eq(#select(2, R.checkConfig({ alphaCount = 1 })), 1, "one line per old key")
end)

T.test("Z1 the three rows: right after Escort at your level, a chance slider by 5, a +50..+300 slider by 10 and an On/Off, kept and read back, config.lua's values by default", function()
  T.eq(#R.WORLD_FIELDS, 17, "seventeen rows in all")
  T.eq(R.WORLD_FIELDS[11].key, "raiseEscort"); T.eq(R.WORLD_FIELDS[12].key, "enhancedChancePercent"); T.eq(R.WORLD_FIELDS[13].key, "raidSizeMaxPercent"); T.eq(R.WORLD_FIELDS[14].key, "raidGrowth")
  local e = R.worldField("enhancedChancePercent")
  T.eq(e.kind, "slider"); T.eq(e.min, 0); T.eq(e.max, 100); T.eq(e.step, 5); T.eq(e.unit, "%"); T.falsy(e.plus); T.falsy(e.off)
  T.eq(R.worldShow(e, 15), "15%"); T.eq(R.worldShow(e, 0), "0%")
  local f = R.worldField("raidSizeMaxPercent")
  T.eq(f.kind, "slider"); T.eq(f.min, 50); T.eq(f.max, 300); T.eq(f.step, 10); T.eq(f.unit, "%"); T.truthy(f.plus); T.falsy(f.off)
  T.eq(R.worldField("raidGrowth").kind, "switch")
  T.eq(R.worldShow(f, 100), "+100%"); T.eq(R.worldShow(f, 50), "+50%")
  local d = R.worldDefaults(BASE)
  T.eq(d.enhancedChancePercent, 50, "50% by default"); T.eq(d.raidSizeMaxPercent, 100, "up to +100% by default"); T.eq(d.raidGrowth, false); T.eq(d.alphaChancePercent, 20)
  local d2 = R.worldDefaults({ enhancedChance = 0.4, raidSizeMax = 300, raidGrowth = true })
  T.eq(d2.enhancedChancePercent, 40); T.eq(d2.raidSizeMaxPercent, 300); T.eq(d2.raidGrowth, true)
  T.eq(R.worldDefaults({ raidSizeMax = 314 }).raidSizeMaxPercent, 300, "steps of 10, up to 300"); T.eq(R.worldDefaults({ enhancedChance = 0.12 }).enhancedChancePercent, 10, "steps of 5")
  T.eq(R.worldDefaults({ alphas = false }).alphaChancePercent, 0, "alphas = false reads 0%")
  T.eq(R.worldClean({ raidSizeMaxPercent = 20 }, d).raidSizeMaxPercent, 50); T.eq(R.worldClean({ raidSizeMaxPercent = 900 }, d).raidSizeMaxPercent, 300)
  T.eq(R.worldClean({ raidSizeMaxPercent = 112 }, d).raidSizeMaxPercent, 110); T.eq(R.worldClean({ enhancedChancePercent = 130 }, d).enhancedChancePercent, 100)
  T.eq(R.worldClean({ raidGrowth = 1 }, d).raidGrowth, true); T.eq(R.worldClean({ raidGrowth = 0 }, d).raidGrowth, false)
  local o = R.worldOverlay(BASE, R.worldClean({ enhancedChancePercent = 35, raidSizeMaxPercent = 170, raidGrowth = true }, d))
  T.eq(o.enhancedChance, 0.35); T.eq(o.raidSizeMax, 170); T.eq(o.raidGrowth, true); T.eq(o.alphaCount, nil)
  T.eq(R.worldOverlay(BASE, R.worldClean({}, d)).raidSizeMax, 100)
  T.contains(R.worldLine(R.worldClean({ enhancedChancePercent = 35, raidSizeMaxPercent = 170, raidGrowth = true }, d)), "enhanced raid chance 35%, enhanced raid size up to +170%, enhanced raid grows with the base On, enhanced boss raids On, raiders fight back")
  -- the file: written, read back, and an older file with no such key takes config.lua's values
  local vals = R.worldClean({ enhancedChancePercent = 5, raidSizeMaxPercent = 230, raidGrowth = true }, d)
  local text = R.worldsText({ [R.worldKey(WID)] = vals })
  T.contains(text, "raiseEscort=1\nenhancedChancePercent=5\nraidSizeMaxPercent=230\nraidGrowth=1\nenhancedBoss=1\nfightBack=1\n")
  T.notContains(text, "alphaCount"); T.notContains(text, "alphaUpTo")
  local back = R.parseWorlds(text)[R.worldKey(WID)]
  T.eq(back.enhancedChancePercent, 5); T.eq(back.raidSizeMaxPercent, 230); T.eq(back.raidGrowth, 1)
  local nkeys = 0
  for _ in pairs(back) do nkeys = nkeys + 1 end
  T.eq(nkeys, 17, "seventeen keys round-trip through the ini text")
  local c = R.worldClean(back, d)
  T.eq(c.enhancedChancePercent, 5); T.eq(c.raidSizeMaxPercent, 230); T.eq(c.raidGrowth, true)
  -- an ini of the older build still carrying alphaCount and alphaUpTo: passed over, never an error
  local withOld = R.parseWorlds("[" .. WID .. "]\nalphaCount=3\nalphaUpTo=0\nraidSizeMaxPercent=90\n")[R.worldKey(WID)]
  T.eq(withOld.alphaCount, nil, "the old key is not kept"); T.eq(R.worldClean(withOld, d).raidSizeMaxPercent, 90)
  -- alphaCount=0 of the older page ("Alphas per raid: Off") is the new off: an alpha chance of 0%, whatever the chance key says
  local offW, _, conv = R.parseWorlds("[" .. WID .. "]\nalphaCount=0\nalphaChancePercent=15\nalphaUpTo=0\n")
  local off = offW[R.worldKey(WID)]
  T.eq(off.alphaChancePercent, 0, "alphaCount=0 turns the alphas off"); T.eq(R.worldClean(off, d).alphaChancePercent, 0); T.eq(conv, 1)
  T.eq(off.alphaCount, nil); T.eq(off.alphaUpTo, nil, "the old keys are dropped")
  local offLate = R.parseWorlds("[" .. WID .. "]\nalphaChancePercent=15\nalphaCount=0\n")[R.worldKey(WID)]
  T.eq(offLate.alphaChancePercent, 0, "whatever the order of the lines")
  local on, _, convOn = R.parseWorlds("[" .. WID .. "]\nalphaCount=2\nalphaChancePercent=15\n")
  T.eq(on[R.worldKey(WID)].alphaChancePercent, 15, "alphaCount=2 keeps the chance"); T.eq(convOn, 0)
  local none = R.parseWorlds("[" .. WID .. "]\nalphaCount=0\n")[R.worldKey(WID)]
  T.eq(R.worldClean(none, d).alphaChancePercent, 0, "alphaCount=0 with no chance key: off")
  local old = R.parseWorlds("[" .. WID .. "]\nfightBack=0\n")[R.worldKey(WID)]
  T.eq(old.raidSizeMaxPercent, nil, "an older file has no such key")
  -- config.lua's raidSizeMax of 0 (no raid is enhanced) is kept by the overlay, whatever the world's row says; any other value gives way
  local vals = R.worldClean({ raidSizeMaxPercent = 200 }, d)
  T.eq(R.worldOverlay({ raidSizeMax = 0 }, vals).raidSizeMax, 0, "config.lua's off switch wins")
  T.eq(R.worldOverlay({ raidSizeMax = 100 }, vals).raidSizeMax, 200, "otherwise the world's row")
  T.eq(R.worldOverlay({}, vals).raidSizeMax, 200, "a config that says nothing: the world's row")
  local cd = R.worldDefaults({ enhancedChance = 0.5, raidSizeMax = 150, raidGrowth = true })
  T.eq(R.worldClean(old, cd).raidSizeMaxPercent, 150, "missing: config.lua's value"); T.eq(R.worldClean(old, cd).enhancedChancePercent, 50)
  T.eq(R.worldClean(old, cd).raidGrowth, true)
end)

T.finish("test_rules")
