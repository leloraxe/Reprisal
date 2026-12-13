-- Shared setup of the test_flow_*.lua files: the config text, the worlds and raids they build, and the helpers more than one file uses.
-- Plain Lua, no dependency. Needs REPRISAL_MOD. Returns a table of the helpers by name.
local here = debug.getinfo(1, "S").source:gsub("^@", ""):match("^(.*)/[^/]*$") or "."
package.path = here .. "/?.lua;" .. package.path
local T = require("lib")
local M = require("mock")
local mod = assert(os.getenv("REPRISAL_MOD"), "REPRISAL_MOD not set")

local function cfgSource(extra)
  local f = assert(io.open(mod .. "/config.lua", "r"))
  local text = f:read("a")
  f:close()
  -- the tests run with a chance of 1, no enhanced raid and the game's own raider count, also in a boss raid (the enhanced raid's own tests ask for more) and no minimum level (the rising chance and the minimum levels have tests of their own, which set them)
  -- bossChoice "faction" is the default of the tests, the first behaviour: most of them are about a raid and its own faction's
  -- boss. The random mode's tests say so in their extra lines (RANDOM below).
  return "local cfg = (function()\n" .. text .. "\nend)()\ncfg.chanceStart = 1.0\ncfg.alphaChance = 1.0\ncfg.enhancedChance = 0.0\ncfg.raidSizeMax = 0\ncfg.minBossLevel = {}\ncfg.bossChoice = \"faction\"\n" .. (extra or "") .. "\nreturn cfg\n"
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

local function levelOf(inc, h) return tonumber(h.members(inc)[1]:match("/(%d+)/")) end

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

local function fileText(path)
  local f = io.open(path, "r")
  if not f then return nil end
  local t = f:read("a"); f:close()
  return t
end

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

local CHANCE = "cfg.chanceStart = 0.05\ncfg.chanceStep = 0.05"          -- the shipped chance (the tests run with 1 otherwise)

-- the roll lines of every raid: a tower boss's ("boss chance:") and a raid of Pals' ("alpha chance:", its own fixed chance), in order
local function chanceLines(h)
  local out = {}
  for _, l in ipairs(h.linesWith(" chance: step")) do if l:find("boss chance: step", 1, true) or l:find("alpha chance: step", 1, true) then out[#out + 1] = l end end
  return out
end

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

local WORLD_ID = "0123456789ABCDEF0123456789ABCDEF"

local function withWorld(w, id)
  w.add("PalGameInstance", M.newObject("PalGameInstance", { GetSelectedWorldSaveDirectoryName = function() return id end }))
  return w
end

local function iniOf(id, lines) return "[" .. id .. "]\n" .. table.concat(lines, "\n") .. "\n" end

local function writeIni(text) return function(dir) local f = assert(io.open(dir .. "/world-settings.ini", "wb")); f:write(text); f:close() end end

local announceWorld = world

local function calls(names)   -- count the game lookups the mod makes, by name
  local seen = {}
  local realFind, realAll = _G.StaticFindObject, _G.FindAllOf
  _G.StaticFindObject = function(path) seen[#seen + 1] = path; return realFind(path) end
  _G.FindAllOf = function(name) seen[#seen + 1] = name; return realAll(name) end
  return seen, function() _G.StaticFindObject, _G.FindAllOf = realFind, realAll end
end

local RANDOM = "cfg.bossChoice = 'random'"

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

-- the alpha test world (one base of level 0, the players and the Pals at 52: the boss, the alphas and the escort all come at 52,
-- the plain average, since 2026-12-07) with the given players: a list of addPlayer options (default: one member who has beaten
-- every alpha). Returns the world and the players.
local function aworld(players, o)
  o = o or {}
  local w = M.newWorld({ items = ITEMS, alphaIds = o.alphaIds or ALPHA_IDS })
  w.addBase({ level = 0, pos = { x = 0.0, y = 0.0, z = 0.0 }, workers = { 52, 52, 52, 52, 52, 52, 52, 52, 52, 52 } })
  local ps = {}
  for _, q in ipairs(players or { { alphas = ALL_BEATEN } }) do
    local opt = { level = 52, pos = { x = 1000.0, y = 1000.0, z = 0.0 } }
    for k, v in pairs(q) do opt[k] = v end
    ps[#ps + 1] = w.addPlayer(opt)
  end
  return w, ps
end

local function aboot(w, extra, o)
  o = o or {}
  return M.boot({ world = w, alphasLua = o.alphasLua or ALPHAS_LUA, loot = o.loot, config = cfgSource(extra) })
end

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

local TWO = "BOSS_AlphaTwo/52/no"

return {
  cfgSource = cfgSource,
  rowOf = rowOf,
  world = world,
  ALL7 = ALL7,
  NOGATE = NOGATE,
  NINJA = NINJA,
  raid = raid,
  bossWrites = bossWrites,
  play3 = play3,
  announced = announced,
  levelOf = levelOf,
  lootItems = lootItems,
  ITEMS = ITEMS,
  lworld = lworld,
  bossRaid = bossRaid,
  fileText = fileText,
  GATE_READS = GATE_READS,
  gateReads = gateReads,
  gworld = gworld,
  ninjaRaid = ninjaRaid,
  allNinja = allNinja,
  CHANCE = CHANCE,
  chanceLines = chanceLines,
  statePath = statePath,
  fullRaid = fullRaid,
  isBoss = isBoss,
  WORLD_ID = WORLD_ID,
  withWorld = withWorld,
  iniOf = iniOf,
  writeIni = writeIni,
  announceWorld = announceWorld,
  calls = calls,
  RANDOM = RANDOM,
  playAnnounced = playAnnounced,
  ALPHAS_LUA = ALPHAS_LUA,
  ALPHA_IDS = ALPHA_IDS,
  ALL_BEATEN = ALL_BEATEN,
  G1 = G1,
  G2 = G2,
  G3 = G3,
  G4 = G4,
  G5 = G5,
  aworld = aworld,
  aboot = aboot,
  waveTotal = waveTotal,
  palRaid = palRaid,
  TWO = TWO,
}
