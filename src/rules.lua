-- Reprisal: the rules. Pure logic: no game object, no io, no loader global. Loads under plain Lua 5.4 and 5.5.
-- Faction parsing, wave decision, boss level, goons, loot roll, config checks.
local R = {}

R.VERSION = "0.4.1-beta"
R.TOP_PALS = 10          -- the base-worker sample, used only when no Palbox can be read
R.PALBOX_SLOTS = 960     -- slots read per player, party first (a full Palbox)

local DEFAULTS = {
  dev = false, chanceStart = 0.0, chanceStep = 0.10, minLevel = 20, maxLevel = 100, fallbackMaxLevel = 65, playerRadiusCm = 7000,
  raiseGoons = true, raidIdleResetSeconds = 1800, logMaxKB = 512,
  requireBeaten = true, gateUnreadable = "no boss", lootTo = "clan in base", announce = true, bodySeconds = 5,
  bossChoice = "faction",
  alphas = true,
  fightBack = true,
  bossCancelPercent = 300, negotiator = "on", palShare = 33, levelBonus = 0, lootBonus = 0, alphaChance = 0.20, alphasAnyRegion = true,
  enhancedChance = 0.50, raidSizeMax = 100, raidGrowth = false, enhancedBoss = true,
  alphaExclude = { "BOSS_IceNarwhal", "BOSS_IceNarwhal_Fire", "BOSS_PoseidonOrca", "BOSS_Umihebi" },
}

-- The tower names of the game's enum EPalBossType (class map): the spellings a tower boss may carry as the Key of
-- PalPlayerRecordData.TowerBossDefeatFlag. Only used to tell "this flag is keyed the way the mod expects" from "it is not".
-- Also the spellings of the game's expedition table (DT_CharacterTeamMissionDataTable: DefeatVolcanoBoss, DefeatSkyIslandBoss),
-- so that a flag keyed that way is never read as "not beaten". DarkIslandBoss is left OUT on purpose: it may be Bjorn's tower
-- (unverified), and a key the mod does not know gives "unreadable", never a silent "no".
-- On the real server (2026-11-28) the game keys a beaten tower as BOSS_BATTLE_NAME_<name> (BOSS_BATTLE_NAME_GrassBoss, ...ForestBoss,
-- ...ElectricBoss, ...DesertBoss, ...SnowBoss): R.normKey drops that prefix, so a key reads the same with or without it.
R.TOWER_PREFIX = "BOSS_BATTLE_NAME_"
R.KNOWN_TOWER_KEYS = { "GrassBoss", "ElectricBoss", "ForestBoss", "SnowBoss", "DesertBoss", "SakurajimaBoss", "VikingBoss",
  "SorajimaBoss", "KingWhaleBoss", "WorldTreeMiddleBoss1", "WorldTreeMiddleBoss2", "WorldTreeMiddleBoss3", "WorldTreeBoss",
  "VolcanoBoss", "SkyIslandBoss" }
R.GATE_UNREADABLE = { ["no boss"] = true, ["boss"] = true }
R.LOOT_TO = { ["clan in base"] = true, ["anyone in base"] = true }
R.BOSS_CHOICE = { random = true, faction = true }
R.NEGOTIATOR = { on = true, off = true }

-- ---------------------------------------------------------------- faction

-- Group name -> faction, grade (grade is nil for `Invader_Group_NPC_<Faction>`). A group that is not a human faction
-- group answers nil and a reason: "monster" or "unknown".
function R.parseGroup(name)
  if type(name) ~= "string" then return nil, "unknown" end
  local grade, faction = name:match("^Invader_Group_NPC_Grade(%d+)_(%w+)$")
  if faction then return faction, tonumber(grade) end
  faction = name:match("^Invader_Group_NPC_(%w+)$")
  if faction and not faction:match("^Grade%d") then return faction end
  if name:match("^Invader_Group_Monster_") then return nil, "monster" end
  return nil, "unknown"
end

-- rows: list of { group = text, wave = number } -> map group -> highest wave.
function R.waveTotals(rows)
  local totals = {}
  for _, r in ipairs(rows or {}) do
    local wave = type(r.wave) == "number" and math.tointeger(r.wave) or nil
    if type(r.group) == "string" and wave and wave >= 1 then
      if not totals[r.group] or wave > totals[r.group] then totals[r.group] = wave end
    end
  end
  return totals
end

-- ---------------------------------------------------------------- the members of the raid groups (random boss mode)

-- A row of DT_PalInvader lists up to five kinds of member, A to E: CharactorID_<k> (sic), Otomo_<k>, Number_<k>, LevelMin_<k>;
-- "no" means empty. G.waveRows reads them as plain `kinds` = list of { id, otomo, number, level }; the table kept at start-up is
-- t[group][wave] = the kinds of that wave that are not empty, in the order of the row.
local function emptyId(v) return type(v) ~= "string" or v == "" or v == "no" or v == "None" or v == "?" end

-- One kind, cleaned: { id, otomo ("no" when none), number (whole, 1 or more), level (a number or nil) }, or nil when it is empty.
function R.cleanKind(k)
  if type(k) ~= "table" or emptyId(k.id) then return nil end
  local number = type(k.number) == "number" and math.tointeger(k.number) or nil
  if not number or number < 1 then return nil end
  return { id = k.id, otomo = emptyId(k.otomo) and "no" or k.otomo, number = number, level = type(k.level) == "number" and k.level or nil }
end

-- rows: list of { group, wave, kinds } -> t[group][wave] = list of clean kinds. Several rows of one group and wave (one per
-- biome) carry the same members: the first one with a kind is kept. A row with no kind adds nothing.
function R.memberTable(rows)
  local t = {}
  for _, r in ipairs(rows or {}) do
    local wave = type(r.wave) == "number" and math.tointeger(r.wave) or nil
    if type(r.group) == "string" and wave and wave >= 1 and type(r.kinds) == "table" then
      local kinds = {}
      for _, k in ipairs(r.kinds) do
        local c = R.cleanKind(k)
        if c then kinds[#kinds + 1] = c end
      end
      if #kinds > 0 then
        t[r.group] = t[r.group] or {}
        if not t[r.group][wave] then t[r.group][wave] = kinds end
      end
    end
  end
  return t
end

-- The wave-1 row name of each group (the first such row read): what a raid holds as its ChosenInvaderDataRowName. Rows
-- without a name are skipped. Returns group -> row name.
function R.firstRows(rows)
  local t = {}
  for _, r in ipairs(rows or {}) do
    local wave = type(r.wave) == "number" and math.tointeger(r.wave) or nil
    if type(r.group) == "string" and type(r.name) == "string" and r.name ~= "" and wave == 1 and not t[r.group] then
      t[r.group] = r.name
    end
  end
  return t
end

-- The group a raid of `faction` is made of at `grade`: the Police have one group, the others one per grade.
-- The grade number in any raid group name (a raid of Pals has one too: Invader_Group_Monster_Grade4_Sakurajima), or nil.
function R.groupGrade(name)
  if type(name) ~= "string" then return nil end
  local g = name:match("^Invader_Group_[%w]+_Grade(%d+)_")
  return g and tonumber(g) or nil
end

-- The grade of a raid's group, whether it is a faction's (Invader_Group_NPC_Grade4_Ninja) or a raid of Pals'; nil for the Police.
function R.raidGrade(group)
  local _, grade = R.parseGroup(group)
  if type(grade) ~= "number" then grade = R.groupGrade(group) end
  return grade
end

-- Two base ids (tables of A, B, C, D) are the same base.
function R.sameGid(a, b)
  return type(a) == "table" and type(b) == "table" and a.A == b.A and a.B == b.B and a.C == b.C and a.D == b.D
end

function R.targetGroup(faction, grade)
  if faction == "Police" then return "Invader_Group_NPC_Police" end
  if type(faction) ~= "string" or not faction:match("^%w+$") or type(grade) ~= "number" then return nil end
  return "Invader_Group_NPC_Grade" .. math.tointeger(grade) .. "_" .. faction
end

-- The wave row of a group that stands for wave `wave`: the same wave, or the group's last one when it has fewer (the nearest
-- lower one when a wave has no row). Returns kinds, wave used; nil when the group has nothing.
function R.waveOf(t, group, wave)
  local g = type(t) == "table" and t[group] or nil
  if not g then return nil end
  local last = 0
  for w in pairs(g) do if w > last then last = w end end
  local use = math.min(math.tointeger(wave) or 1, last)
  while use >= 1 and not g[use] do use = use - 1 end
  if use < 1 then return nil end
  return g[use], use
end

-- For a raid whose group has no grade (the Police): the grade of `faction` whose rows (at this wave, LevelMin_A) are closest to
-- `level`, the lower grade on a tie. Returns the grade, or nil and a reason.
function R.pickGrade(t, faction, level, wave)
  if type(level) ~= "number" then return nil, "the level of member 1 is not a number" end
  local best, bestD
  for grade = 1, 9 do
    local group = R.targetGroup(faction, grade)
    local kinds = group and R.waveOf(t, group, wave)
    local at = kinds and kinds[1] and kinds[1].level
    if type(at) == "number" then
      local d = math.abs(at - level)
      if not bestD or d < bestD then best, bestD = grade, d end
    end
  end
  if not best then return nil, "no grade of " .. tostring(faction) .. " has member rows" end
  return best
end

-- The kinds of a wave spread by Number, in order: { {id, otomo}, ... }.
function R.expandKinds(kinds)
  local out = {}
  for _, k in ipairs(kinds or {}) do
    for _ = 1, k.number do out[#out + 1] = { id = k.id, otomo = k.otomo } end
  end
  return out
end

-- `list` laid over exactly `n` slots: cut when it is longer, cycled from its start when it is shorter. Never more than n.
function R.fillSlots(list, n)
  local out = {}
  if #list == 0 then return out end
  for i = 1, n do out[i] = list[(i - 1) % #list + 1] end
  return out
end

-- What each slot of an incident with `n` members becomes at raid wave `wave` when the raid turns to `group`: { slots, wave, kinds }
-- (slots[i] = { id, otomo }; wave = the wave of the group used), or nil and a reason when the group has no member rows.
function R.turnPlan(t, group, wave, n)
  if type(t) ~= "table" then return nil, "the member rows of the raid table were not read" end
  if type(group) ~= "string" then return nil, "no target group" end
  local kinds, used = R.waveOf(t, group, wave)
  if not kinds then return nil, group .. " has no member rows" end
  local flat = R.expandKinds(kinds)
  return { slots = R.fillSlots(flat, n), wave = used, kinds = #flat }
end

-- One of n things by a draw r in [0, 1): 1..n.
function R.pickIndex(r, n)
  if type(r) ~= "number" or r ~= r or r < 0 then return 1 end
  local i = math.floor(r * n) + 1
  if i > n then i = n end
  return i
end

-- ---------------------------------------------------------------- config

local function validId(s) return type(s) == "string" and #s >= 1 and #s <= 80 and s:match("^[%w_]+$") ~= nil end
R.validId = validId

local function number(v, lo, hi, default, name, notes)
  if type(v) ~= "number" or v ~= v or v < lo or v > hi then
    if v ~= nil then notes[#notes + 1] = "config " .. name .. " must be a number from " .. lo .. " to " .. hi .. ", using " .. tostring(default) end
    return default
  end
  return v
end

local function integer(v, lo, hi, default, name, notes)
  local n = number(v, lo, hi, default, name, notes)
  return math.tointeger(math.floor(n)) or default
end

-- A display name that goes into the announcement: 1 to 40 characters, letters, digits, spaces, dots, dashes, apostrophes
-- (no control character, no markup: it is shown to the players as it is).
function R.validDisplayName(v)
  return type(v) == "string" and #v >= 1 and #v <= 40 and v:match("^[%w %.%-']+$") ~= nil and v:match("%S") ~= nil
end

-- Plain values of the config, checked. Returns cfg (a new table) and a list of notes (one log line each).
-- The boss map and the loot table are checked apart (checkBosses, checkLootTable) once the game tables can answer.
function R.checkConfig(raw)
  raw = type(raw) == "table" and raw or {}
  local notes = {}
  local cfg = {}
  cfg.dev = raw.dev == true
  cfg.chanceStart = number(raw.chanceStart, 0, 1, DEFAULTS.chanceStart, "chanceStart", notes)
  cfg.chanceStep = number(raw.chanceStep, 0, 1, DEFAULTS.chanceStep, "chanceStep", notes)
  if raw.bossChance ~= nil then
    notes[#notes + 1] = "config bossChance is gone, ignored: the chance starts at chanceStart and rises by chanceStep"
  end
  cfg.minLevel = integer(raw.minLevel, 1, 999, DEFAULTS.minLevel, "minLevel", notes)
  cfg.maxLevel = integer(raw.maxLevel, 0, 999, DEFAULTS.maxLevel, "maxLevel", notes)
  cfg.fallbackMaxLevel = integer(raw.fallbackMaxLevel, 1, 999, DEFAULTS.fallbackMaxLevel, "fallbackMaxLevel", notes)
  cfg.playerRadiusCm = number(raw.playerRadiusCm, 100, 1000000, DEFAULTS.playerRadiusCm, "playerRadiusCm", notes)
  cfg.raiseGoons = raw.raiseGoons ~= false
  -- the escort comes at the players' own level (PK, 2026-12-07: "they do not have a gap like this"): no offset any more
  if raw.goonLevelOffset ~= nil then
    notes[#notes + 1] = "config goonLevelOffset is gone, ignored: the escort comes at your level (the average of the players and their strongest Pals)"
  end
  cfg.raidIdleResetSeconds = integer(raw.raidIdleResetSeconds, 60, 86400, DEFAULTS.raidIdleResetSeconds, "raidIdleResetSeconds", notes)
  cfg.logMaxKB = integer(raw.logMaxKB, 16, 102400, DEFAULTS.logMaxKB, "logMaxKB", notes)
  cfg.bosses = type(raw.bosses) == "table" and raw.bosses or {}
  cfg.requireBeaten = raw.requireBeaten ~= false
  cfg.gateUnreadable = DEFAULTS.gateUnreadable
  if type(raw.gateUnreadable) == "string" and R.GATE_UNREADABLE[raw.gateUnreadable] then
    cfg.gateUnreadable = raw.gateUnreadable
  elseif raw.gateUnreadable ~= nil then
    notes[#notes + 1] = "config gateUnreadable must be \"no boss\" or \"boss\", using \"no boss\""
  end
  cfg.bossChoice = DEFAULTS.bossChoice
  if type(raw.bossChoice) == "string" and R.BOSS_CHOICE[raw.bossChoice] then
    cfg.bossChoice = raw.bossChoice
  elseif raw.bossChoice ~= nil then
    notes[#notes + 1] = "config bossChoice must be \"faction\" or \"random\", using \"faction\""
  end
  cfg.lootTo = DEFAULTS.lootTo
  if type(raw.lootTo) == "string" and R.LOOT_TO[raw.lootTo] then
    cfg.lootTo = raw.lootTo
  elseif raw.lootTo ~= nil then
    notes[#notes + 1] = "config lootTo must be \"clan in base\" or \"anyone in base\", using \"clan in base\""
  end
  cfg.announce = raw.announce ~= false   -- on, unless the config says false
  cfg.alphas = raw.alphas ~= false   -- on, unless the config says false
  if raw.alphas ~= nil and type(raw.alphas) ~= "boolean" then
    notes[#notes + 1] = "config alphas must be true or false, using true"
  end
  cfg.fightBack = raw.fightBack ~= false   -- on, unless the config says false
  if raw.fightBack ~= nil and type(raw.fightBack) ~= "boolean" then
    notes[#notes + 1] = "config fightBack must be true or false, using true"
  end
  cfg.alphaExclude, cfg.alphaExcludeSet = {}, {}
  local exclude = raw.alphaExclude
  if exclude ~= nil and type(exclude) ~= "table" then
    notes[#notes + 1] = "config alphaExclude must be a list of boss ids, using the default list"
    exclude = nil
  end
  if exclude == nil then exclude = DEFAULTS.alphaExclude end
  for i, id in ipairs(exclude) do
    if validId(id) then
      if not cfg.alphaExcludeSet[id:lower()] then
        cfg.alphaExcludeSet[id:lower()] = true
        cfg.alphaExclude[#cfg.alphaExclude + 1] = id
      end
    else
      notes[#notes + 1] = "config alphaExclude entry " .. i .. " ignored: a boss id is letters, digits and underscores"
    end
  end
  -- a boss raid costs more to cancel (PK: "300% of the price, up to 1000%"; 100 = the game's own price)
  cfg.bossCancelPercent = integer(raw.bossCancelPercent, 100, 1000, DEFAULTS.bossCancelPercent, "bossCancelPercent", notes)
  -- the share of the raiding players' Pals (Palbox + party) the boss level counts: a whole number from 1 to 100 (percent)
  cfg.palShare = integer(raw.palShare, 1, 100, DEFAULTS.palShare, "palShare", notes)
  -- the boss level bonus (PK, 2026-12-07: the difficulty slider raises the boss level, "abstract +0% to +100%")
  cfg.levelBonus = integer(raw.levelBonus, 0, 100, DEFAULTS.levelBonus, "levelBonus", notes)
  -- the loot bonus (PK, 2026-12-07): every amount of Reprisal's loot grows by this percent, chances stay
  cfg.lootBonus = integer(raw.lootBonus, 0, 200, DEFAULTS.lootBonus, "lootBonus", notes)
  -- how many alphas a raid of Pals brings follows the raid's size now (PK, 2026-12-13: R.alphaCountFor); the two old keys that
  -- fixed it are ignored, with one note each
  for _, old in ipairs({ "alphaCount", "alphaUpTo" }) do
    if raw[old] ~= nil then
      notes[#notes + 1] = "config " .. old .. " is gone, ignored: a raid of Pals brings as many alphas as its size says (1 to 4)"
    end
  end
  -- the alphas' own chance (PK, 2026-12-07: "the alpha basically become your fixed chance, per crazy pals raids", "15%"): fixed,
  -- not the clan's rising chance, and a placed alpha leaves the clan's chance where it is
  cfg.alphaChance = number(raw.alphaChance, 0, 1, DEFAULTS.alphaChance, "alphaChance", notes)
  -- alphas of any region (PK, 2026-12-07: "id like if its random region"), not only the raided base's
  cfg.alphasAnyRegion = raw.alphasAnyRegion ~= false
  if raw.alphasAnyRegion ~= nil and type(raw.alphasAnyRegion) ~= "boolean" then
    notes[#notes + 1] = "config alphasAnyRegion must be true or false, using true"
  end
  -- the ENHANCED RAID (PK, 2026-12-13): a raid with more raiders. Every raid rolls once at enhancedChance, and every boss raid
  -- (tower boss or alphas) is one while enhancedBoss is on (the default). raidSizeMax: an enhanced raid rolls once how much it grows, +50% up to this (R.rollExtra);
  -- raidGrowth: also more as the raid's level (drawn from the base) rises (R.raidTarget)
  cfg.enhancedChance = number(raw.enhancedChance, 0, 1, DEFAULTS.enhancedChance, "enhancedChance", notes)
  -- 0 is not on the page (50 to 300): config.lua only, "no raid is enhanced, a boss raid either" (the tests' fixtures use it)
  cfg.raidSizeMax = integer(raw.raidSizeMax, 0, R.SIZE_MAX, DEFAULTS.raidSizeMax, "raidSizeMax", notes)
  if cfg.raidSizeMax > 0 and cfg.raidSizeMax < R.SIZE_MIN then
    notes[#notes + 1] = "config raidSizeMax must be 0 or from " .. R.SIZE_MIN .. " to " .. R.SIZE_MAX .. ", using " .. DEFAULTS.raidSizeMax
    cfg.raidSizeMax = DEFAULTS.raidSizeMax
  end
  if raw.raidSize ~= nil then
    notes[#notes + 1] = "config raidSize is gone, ignored: use raidSizeMax (the most an enhanced raid grows, +50 to +300)"
  end
  cfg.raidGrowth = raw.raidGrowth == true
  if raw.raidGrowth ~= nil and type(raw.raidGrowth) ~= "boolean" then
    notes[#notes + 1] = "config raidGrowth must be true or false, using false"
  end
  -- enhancedBoss (PK, 2026-12-13): true (default), a boss raid (tower boss or alphas) is always enhanced; false, it rolls enhancedChance once like any raid
  cfg.enhancedBoss = raw.enhancedBoss ~= false
  if raw.enhancedBoss ~= nil and type(raw.enhancedBoss) ~= "boolean" then
    notes[#notes + 1] = "config enhancedBoss must be true or false, using true"
  end
  cfg.negotiator = DEFAULTS.negotiator
  if type(raw.negotiator) == "string" and R.NEGOTIATOR[raw.negotiator] then
    cfg.negotiator = raw.negotiator
  elseif raw.negotiator == "pals off" then
    notes[#notes + 1] = "config negotiator \"pals off\" is gone (the raid's kind cannot be known while the negotiator stands), using \"on\""
  elseif raw.negotiator ~= nil then
    notes[#notes + 1] = "config negotiator must be \"on\" or \"off\", using \"on\""
  end
  cfg.bodySeconds = integer(raw.bodySeconds, 0, 600, DEFAULTS.bodySeconds, "bodySeconds", notes)   -- 0: bodies stay
  cfg.bossNames = {}
  if raw.bossNames ~= nil and type(raw.bossNames) ~= "table" then
    notes[#notes + 1] = "config bossNames must be a table (boss id -> display name), ignored"
  end
  local nameIds = {}
  for boss in pairs(type(raw.bossNames) == "table" and raw.bossNames or {}) do nameIds[#nameIds + 1] = tostring(boss) end
  table.sort(nameIds)
  for _, boss in ipairs(nameIds) do
    local v = raw.bossNames[boss]
    if validId(boss) and R.validDisplayName(v) then
      cfg.bossNames[boss] = v
    else
      notes[#notes + 1] = "config bossNames entry '" .. boss .. "' ignored: a boss id and a name of 1 to 40 letters, digits, spaces, dots, dashes or apostrophes"
    end
  end
  cfg.minBossLevel = {}
  if raw.minBossLevel ~= nil and type(raw.minBossLevel) ~= "table" then
    notes[#notes + 1] = "config minBossLevel must be a table (boss id -> level), ignored"
  end
  local mins = {}
  for boss in pairs(type(raw.minBossLevel) == "table" and raw.minBossLevel or {}) do mins[#mins + 1] = tostring(boss) end
  table.sort(mins)
  for _, boss in ipairs(mins) do
    local v = raw.minBossLevel[boss]
    local n = (type(v) == "number" and v == v and v >= 1 and v <= 999) and math.tointeger(v) or nil
    if validId(boss) and n then
      cfg.minBossLevel[boss] = n
      if cfg.maxLevel > 0 and n > cfg.maxLevel then
        notes[#notes + 1] = "config minBossLevel " .. boss .. " = " .. n .. " is above maxLevel " .. cfg.maxLevel .. ": that boss can never come"
      end
    else
      notes[#notes + 1] = "config minBossLevel entry '" .. boss .. "' ignored: a boss id and a whole level from 1 to 999"
    end
  end
  cfg.towerKeys = {}
  if raw.towerKeys ~= nil and type(raw.towerKeys) ~= "table" then
    notes[#notes + 1] = "config towerKeys must be a table (boss id -> tower name or list of names), ignored"
  end
  for boss, v in pairs(type(raw.towerKeys) == "table" and raw.towerKeys or {}) do
    local list = type(v) == "string" and { v } or v
    local ok = validId(boss) and type(list) == "table" and #list >= 1
    for _, k in ipairs(ok and list or {}) do if not validId(k) then ok = false end end
    if ok then
      cfg.towerKeys[boss] = {}
      for i, k in ipairs(list) do cfg.towerKeys[boss][i] = k end
    else
      notes[#notes + 1] = "config towerKeys entry '" .. tostring(boss) .. "' ignored: a tower name is letters, digits and underscores"
    end
  end
  return cfg, notes
end

-- exists(id) -> true, false, or nil (the table cannot be read). Only an id the table confirms is kept.
-- Returns map faction -> id, notes.
function R.checkBosses(bosses, exists)
  local out, notes = {}, {}
  local names = {}
  for faction in pairs(bosses or {}) do names[#names + 1] = tostring(faction) end
  table.sort(names)
  for _, faction in ipairs(names) do
    local id = bosses[faction]
    if not validId(faction) or not validId(id) then
      notes[#notes + 1] = "boss for '" .. faction .. "' dropped: not a valid name"
    else
      local ok = exists(id)
      if ok == true then
        out[faction] = id
      elseif ok == false then
        notes[#notes + 1] = "boss " .. id .. " (" .. faction .. ") dropped: not a row of the monster character table"
      else
        notes[#notes + 1] = "boss " .. id .. " (" .. faction .. ") dropped: the monster character table cannot be read"
      end
    end
  end
  return out, notes
end

-- ---------------------------------------------------------------- the alpha Pals (alphas.lua)

-- A raid of Pals takes its alpha boss in this wave, or in its last when the group has fewer (PK: "3 to 4 waves, not 5").
R.ALPHA_LAST_WAVE = 4

-- The wave an alpha raid takes its alpha in: ALPHA_LAST_WAVE, or the group's last when it has fewer; nil when the total is unknown.
-- The only value ever written to rec.bossWave (hooks.lua, at the first wave of a raid of Pals).
function R.alphaWave(total)
  return total and math.min(total, R.ALPHA_LAST_WAVE) or nil
end

-- Where the `n` alphas of a raid of Pals go (PK, 2026-12-13: "spread out on the waves, so not necessarily 2 alphas at the end"):
-- each alpha draws its own wave, uniform from `earliest` (the first wave not gone yet) to `last` (R.alphaWave), one rng() draw
-- each and only when there is a choice (earliest < last); several can share a wave, none is forced to the last. Returns
-- { [wave] = count } and the first wave that brings one.
function R.alphaPlan(n, last, earliest, rng)
  local plan, first = {}, nil
  earliest = math.min(math.max(1, earliest or 1), last)
  for _ = 1, n do
    local w = earliest
    if last > earliest then w = earliest + R.pickIndex(rng(), last - earliest + 1) - 1 end
    plan[w] = (plan[w] or 0) + 1
    if not first or w < first then first = w end
  end
  return plan, first
end

-- A wave never takes more alphas than it holds: `room` is the wave's member count. Of the `plan[wave]` alphas planned there, `room`
-- stay; the extra ones go to the next planned wave after it (which checks its own room when its turn comes), or are dropped when
-- no later wave is planned. Changes the plan. Returns the number that stay, the number that moved or were dropped (0 when the
-- wave holds them all) and the wave they moved to (nil: dropped, or none). An unknown room (nil) or a room under 1 changes nothing.
function R.fitAlphaPlan(plan, wave, room)
  local per = plan[wave] or 1
  if type(room) ~= "number" or room < 1 or per <= room then return per, 0, nil end
  local extra, nextWave = per - room, nil
  for w, c in pairs(plan) do if c > 0 and w > wave and (not nextWave or w < nextWave) then nextWave = w end end
  plan[wave] = room
  if nextWave then plan[nextWave] = plan[nextWave] + extra end
  return room, extra, nextWave
end

-- The level of the escort and of the alphas (PK, 2026-12-07: "Escort and alphas = average"): the plain average of the players
-- and their strongest Pals, rounded, no base percentage and no bonus, never above the ceiling and never below 1.
function R.escortLevel(average, ceiling)
  local l = math.tointeger(math.floor(average + 0.5)) or 1
  if type(ceiling) == "number" and ceiling >= 1 and l > ceiling then l = ceiling end
  if l < 1 then l = 1 end
  return l
end

-- The wave that takes a raid's boss: its own (rec.bossWave, an alpha raid: its FIRST alpha wave) or the raid's last (rec.total);
-- nil when neither is known.
function R.bossWaveOf(rec)
  return rec.bossWave or rec.total
end

-- The last wave that can take a boss: the last alpha wave of a raid of Pals (rec.alphaLast), else R.bossWaveOf.
function R.lastBossWave(rec)
  return rec.alphaLast or R.bossWaveOf(rec)
end

-- The alphas of one raid: n draws among the eligible, each one uniform by rng() and on its own, so the same alpha can come
-- twice when the dice say so (PK, 2026-12-07: "It can be the two same boss, if the odds bring it to be"); a draw only when
-- there is a choice (a single alpha draws exactly as before). Returns the list of picks.
function R.pickAlphas(eligible, n, rng)
  local out = {}
  for i = 1, n do
    local k = 1
    if #eligible > 1 then k = R.pickIndex(rng(), #eligible) end
    out[i] = eligible[k]
  end
  return out
end

-- The alpha table of alphas.lua, checked: raw = a list of { id, name, level, spawner }. exists(id) -> true, false or nil (the monster
-- table cannot be read). excludeSet: lower-case ids that never come (config.alphaExclude). An entry that is not well formed, a
-- repeat of an id and spawner, an excluded id and an id the game's monster table does not confirm are dropped, never the table.
-- Returns the list of { id, name, level, spawner, key } (key = the spawner's normalised name, how it is compared with a player's
-- flag), the notes (one line each, the unknown ids on ONE line) and info { total, excluded, unknown, bad }.
-- The raid region of a raid-of-Pals group: the end of Invader_Group_Monster_Grade<g>_<region>, or nil.
function R.monsterRegion(group)
  if type(group) ~= "string" then return nil end
  return group:match("^Invader_Group_Monster_Grade%d+_([A-Za-z]+)$")
end

function R.checkAlphas(raw, exists, excludeSet)
  local list, notes = {}, {}
  local info = { total = 0, excluded = 0, unknown = 0, bad = 0 }
  if type(raw) ~= "table" then
    notes[#notes + 1] = "alphas dropped: alphas.lua does not return a list"
    return list, notes, info
  end
  excludeSet = excludeSet or {}
  local seen, unknown, unreadable = {}, {}, 0
  for i, e in ipairs(raw) do
    info.total = info.total + 1
    local level = type(e) == "table" and type(e.level) == "number" and math.tointeger(e.level) or nil
    if type(e) ~= "table" or not validId(e.id) or not validId(e.spawner) or not level or level < 1 or level > 999 then
      info.bad = info.bad + 1
      notes[#notes + 1] = "alpha entry " .. i .. " dropped: an id, a spawner (letters, digits, underscores) and a whole level from 1 to 999"
    else
      local name = e.name
      if not R.validDisplayName(name) then
        notes[#notes + 1] = "alpha " .. e.id .. ": its name is not usable in the announcement, the id is used"
        name = e.id
      end
      local dup = e.id:lower() .. "|" .. e.spawner:lower()
      if seen[dup] then
        info.bad = info.bad + 1
        notes[#notes + 1] = "alpha " .. e.id .. " (" .. e.spawner .. ") dropped: listed twice"
      elseif excludeSet[e.id:lower()] then
        seen[dup] = true
        info.excluded = info.excluded + 1
      else
        seen[dup] = true
        local ok = exists(e.id)
        if ok == true then
          local region = type(e.region) == "string" and e.region:match("^[A-Za-z]+$") and e.region or nil
          list[#list + 1] = { id = e.id, name = name, level = level, spawner = e.spawner, key = R.normKey(e.spawner), region = region }
        elseif ok == false then
          unknown[#unknown + 1] = e.id
        else
          unreadable = unreadable + 1
        end
      end
    end
  end
  info.unknown = #unknown + unreadable
  local matched, missing = {}, {}
  for _, e in ipairs(raw) do if type(e) == "table" and type(e.id) == "string" then matched[e.id:lower()] = true end end
  for id in pairs(excludeSet) do if not matched[id] then missing[#missing + 1] = id end end
  table.sort(missing)
  for _, id in ipairs(missing) do notes[#notes + 1] = "config alphaExclude " .. id .. " is not an alpha of alphas.lua (nothing to exclude)" end
  if #unknown > 0 then
    local shown = {}
    for k = 1, math.min(#unknown, 8) do shown[k] = unknown[k] end
    notes[#notes + 1] = string.format("%d alpha(s) dropped: not a row of the monster character table (%s%s)", #unknown,
      table.concat(shown, ", "), #unknown > #shown and (" and " .. (#unknown - #shown) .. " more") or "")
  end
  if unreadable > 0 then notes[#notes + 1] = unreadable .. " alpha(s) dropped: the monster character table cannot be read" end
  return list, notes, info
end

-- Which alphas a raid of Pals can bring. list: the checked alphas; level: the raid's boss level (nil = not prepared yet);
-- requireBeaten: the gate is on; gate: nil (not asked yet) or { keys = { [normalised spawner name] = true }, unreadable = bool }
-- (the spawner names set true in the NormalBossDefeatFlag of the online members of the raided clan, and whether a step of that
-- read failed); gateUnreadable: cfg.gateUnreadable. An alpha qualifies when its map level is at or below the boss level and, with the
-- gate on, its spawner is among the keys (one spawner of two alphas unlocks both); a spawner not among them, when the read
-- failed, follows gateUnreadable. Returns "yes" and the eligible list, "no" and nil, or "pending" and nil (the level or the gate is
-- not there yet), then the counts { above, notBeaten, unreadable } and the note of a "boss" answer given on an unreadable gate.
-- region: nil (random mode: any region) or the raid's region (bossChoice "faction": only the alphas of that region; an alpha with no
-- region never comes then), counted as otherRegion.
function R.alphaEligible(list, level, requireBeaten, gate, gateUnreadable, region)
  local counts = { above = 0, notBeaten = 0, unreadable = 0, otherRegion = 0 }
  if type(level) ~= "number" then return "pending", nil, counts end
  local reach = {}
  for _, a in ipairs(list or {}) do
    if region and a.region ~= region then counts.otherRegion = counts.otherRegion + 1
    elseif a.level <= level then reach[#reach + 1] = a else counts.above = counts.above + 1 end
  end
  if #reach == 0 then return "no", nil, counts end
  if not requireBeaten then return "yes", reach, counts end
  if type(gate) ~= "table" then return "pending", nil, counts end
  local out, guessed = {}, false
  for _, a in ipairs(reach) do
    if gate.keys and gate.keys[a.key] then
      out[#out + 1] = a
    elseif gate.unreadable then
      if gateUnreadable == "boss" then out[#out + 1] = a; guessed = true else counts.unreadable = counts.unreadable + 1 end
    else
      counts.notBeaten = counts.notBeaten + 1
    end
  end
  if #out == 0 then return "no", nil, counts end
  return "yes", out, counts, guessed
end

-- ---------------------------------------------------------------- the negotiator, the cancel price

-- The negotiator's price of a boss raid: whole number, rounded down, percent of the game's own price (100 = unchanged).
function R.cancelPrice(old, percent)
  if math.type(old) ~= "integer" or old < 0 or math.type(percent) ~= "integer" or percent < 100 then return nil end
  return old * percent // 100
end

-- Should the negotiator leave as soon as he stands? mode: config.negotiator. "on": never (the game's own negotiator, whose boss price
-- is rolled when he stands). "off": always.
function R.negotiatorLeaves(mode)
  return mode == "off"
end

-- ---------------------------------------------------------------- waves

-- THE RAID RECORD, one plain table per raid (keyed by the incident), shared by hooks.lua, boss.lua, dev.lua and read by fight.lua
-- (rec.wave only). Plain values only: numbers, strings, booleans and small copies, never a game object. Each field, once:
--   the tracker (this file): row (chosen row name), wave (waves counted so far), total (waves of the group, nil when unknown),
--     startedAt/lastAt (seconds), fromInit (made by OnInitialized before wave 1), gates (boss id -> gate answer),
--     placed (the boss turn was taken; set BEFORE the write, so a second fire places nothing), bossWritten (the write worked),
--     lootGiven (the loot of its death was granted).
--   hooks.lua, at the first wave: faction (the clan of the raid's row), alphaRaid/alphaRegion/alphaLast (a raid of Pals: its bosses
--     are alphas; alphaLast is the last wave that brings one, R.alphaWave), bossWave (the first boss wave: alphaLast until the
--     roll; then boss.lua sets the first wave of rec.alphaPlan, R.alphaPlan), wantBoss (what the raid is waiting for: a boss id, "random" or
--     "alpha"; a request, not yet a choice).
--   boss.lua, the roll: decided ("hit": the raid is a boss raid; "miss": a normal one), clanUsed/stepAt/raisedTo/counted (the clan
--     counted once and its chance steps), lastNote (last "not eligible" log), preRoll/preClaimed (the negotiator's roll), synced.
--   boss.lua, the level and the gate: pre (the boss level with the base id and position it was read at), group/clan/clanWhy
--     (the raided clan: copies of numbers), alphaGate.
--   boss.lua, the choice: chosenBoss (the id of the boss drawn in random mode, or the clan's boss of a dev force), alphaPicks (the
--     drawn alphas: id, name, level, spawner; alphaPick is the first, alphaNext how many were written), bossFaction (the clan whose boss it is; the raid is turned to it).
--   boss.lua, turning and placing: turnSkipped/turnGrade/titleTried/titleRow (the raid turned to bossFaction), bossId (the first
--     id really written), bosses (every boss written: { id, alpha = its pick or nil, dead }: what the death hook compares),
--     placedWaves (wave -> true once its turn was taken), bossLevel (the level written), deadActors (deaths already counted).
--   dev.lua: forced (a claimed dev force).
-- Which boss id is which: wantBoss is the ask, chosenBoss/alphaPick.id the choice, bossId the fact once written.
local Tracker = {}
Tracker.__index = Tracker

-- One record per raid incident, found by a text key. A record holds plain values only.
function R.newTracker(maxRecords)
  return setmetatable({ recs = {}, n = 0, max = maxRecords or 32 }, Tracker)
end

function Tracker:get(key) return self.recs[key] end

function Tracker:count() return self.n end

function Tracker:drop(key)
  if self.recs[key] then
    self.recs[key] = nil
    self.n = self.n - 1
  end
end

-- `keep` is the key of the record just made: it is never the one dropped, even when every record carries the same second.
function Tracker:prune(keep)
  while self.n > self.max do
    local oldestKey, oldest
    for k, r in pairs(self.recs) do
      if k ~= keep and (not oldest or r.lastAt < oldest) then oldestKey, oldest = k, r.lastAt end
    end
    if not oldestKey then return end
    self:drop(oldestKey)
  end
end

-- The OnInitialized hook of a raid (about ten seconds before its first wave): a record is made under the key, with no wave
-- yet and no row (the game has not chosen the row then). Any older record under the key is dropped. Returns the record
-- and whether an older one was dropped.
function Tracker:early(key, ctx)
  local had = self.recs[key] ~= nil
  if had then self:drop(key) end
  local rec = { row = nil, wave = 0, startedAt = ctx.now, lastAt = ctx.now, placed = false, bossWritten = false, lootGiven = false, fromInit = true, gates = {} }
  self.recs[key] = rec
  self.n = self.n + 1
  self:prune(key)
  return rec, had
end

-- One wave start of one raid. ctx: row (the chosen row name, text), now (seconds), resetAfter (seconds),
-- total (waves of the group, or nil when unknown), fresh (true when the caller saw this is the FIRST wave of a raid: the
-- incident holds no handle yet; nil/false when unknown or not; it restarts a record only when that one has no known group size or has
-- played its last wave). The wave is only COUNTED here: whether the raid gets its boss
-- is decided apart (boss.lua decide, then R.takeBossTurn).
-- Returns the record and a restart reason: nil, or "first wave" / "other row" / "idle" when an older record under the same key
-- was dropped because this fire starts a new raid. A record made by the OnInitialized hook (wave 0) is adopted, not restarted.
function Tracker:step(key, ctx)
  local rec = self.recs[key]
  local restart
  if rec then
    if rec.wave == 0 then
      if ctx.now - rec.lastAt > ctx.resetAfter then restart = "idle" end
    -- an empty handle list is the first wave of a raid only when the older record is a finished raid: the bodies of the wave before
    -- are removed after a few seconds and each one takes its handle with it, so the list can be empty at wave 2 of the same raid
    elseif ctx.fresh and (not rec.total or rec.wave >= rec.total) then restart = "first wave"
    elseif rec.row ~= ctx.row then restart = "other row"
    elseif ctx.now - rec.lastAt > ctx.resetAfter then restart = "idle" end
  end
  if restart then
    self:drop(key)
    rec = nil
  end
  if not rec then
    rec = { row = ctx.row, wave = 0, startedAt = ctx.now, lastAt = ctx.now, placed = false, bossWritten = false, lootGiven = false, gates = {} }
    self.recs[key] = rec
    self.n = self.n + 1
    self:prune(key)
  end
  rec.row = ctx.row
  rec.wave = rec.wave + 1
  rec.lastAt = ctx.now
  rec.total = ctx.total
  return rec, restart
end

-- True when THIS wave is a boss wave (the boss wave, or one of the alpha waves of a raid of Pals) of a raid whose chance roll said
-- "boss", and its turn was not taken yet. The wave is marked BEFORE the caller writes anything, so a second fire of one wave can
-- never place a second time.
function R.takeBossTurn(rec)
  local at, last = R.bossWaveOf(rec), R.lastBossWave(rec)
  if rec.decided ~= "hit" or not at or rec.wave < at or rec.wave > last then return false end
  if rec.alphaPlan and not rec.alphaPlan[rec.wave] then return false end   -- a raid of Pals: only the waves of its plan
  rec.placedWaves = rec.placedWaves or {}
  if rec.placedWaves[rec.wave] then return false end
  rec.placedWaves[rec.wave] = true
  rec.placed = true
  return true
end

-- ---------------------------------------------------------------- the rising chance (one counter per clan)

R.UNKNOWN_CLAN = "unknown"
R.STATE_HEAD, R.STATE_TAIL = "reprisal-state v1", "end"
R.MAX_CLANS = 500

-- The chance at a step: chanceStart + step * chanceStep, never above 1.
function R.chanceAt(cfg, step)
  local c = cfg.chanceStart + (step or 0) * cfg.chanceStep
  if c > 1 then c = 1 end
  if c < 0 then c = 0 end
  return c
end

-- The chance draw of a raid: true at a chance of 1 or more, false at 0 or less, else one draw from rng() (0 up to 1) that must fall
-- BELOW the chance. Returns the verdict and the number drawn (nil when no draw was needed). Pure: the generator is the caller's.
function R.roll(chance, rng)
  if chance >= 1 then return true end
  if chance <= 0 then return false end
  local draw = rng()
  return draw < chance, draw
end

-- The step at which the chance reaches 1 (the counter never goes above it). 0 when the step adds nothing.
function R.maxStep(cfg)
  if cfg.chanceStep <= 0 or cfg.chanceStart >= 1 then return 0 end
  return math.tointeger(math.ceil((1 - cfg.chanceStart) / cfg.chanceStep - 1e-9)) or 0
end

-- A clan's counter key, made of the guild id numbers (never logged); nil when the guid is not four numbers.
function R.clanKey(g)
  if type(g) ~= "table" then return nil end
  for _, k in ipairs({ "A", "B", "C", "D" }) do
    if math.type(g[k]) ~= "integer" and not (type(g[k]) == "number" and g[k] == math.floor(g[k])) then return nil end
  end
  local ok, key = pcall(string.format, "%d:%d:%d:%d", g.A, g.B, g.C, g.D)
  return ok and key or nil
end

-- The state file as text: a head line, one `<clan key>=<step>` line per clan above the first step (the shared counter is
-- `unknown=<step>`), a tail line. Written whole by the caller, so a half-written file shows by its missing tail.
function R.stateText(steps)
  local keys = {}
  for k, v in pairs(steps) do if v > 0 then keys[#keys + 1] = k end end
  table.sort(keys)
  local out = { R.STATE_HEAD }
  for _, k in ipairs(keys) do out[#out + 1] = k .. "=" .. steps[k] end
  out[#out + 1] = R.STATE_TAIL
  return table.concat(out, "\n") .. "\n"
end

-- The state file read back: a map clan key -> step, or nil and why when ANY line is not what stateText writes (the whole file
-- is then ignored: every clan starts at the first step). A step above the cap is lowered to it.
function R.parseState(text, cfg)
  if type(text) ~= "string" then return nil, "no text" end
  local lines = {}
  for l in (text .. "\n"):gmatch("([^\r\n]*)\r?\n") do lines[#lines + 1] = l end
  while #lines > 0 and lines[#lines] == "" do lines[#lines] = nil end
  if lines[1] ~= R.STATE_HEAD then return nil, "the head line is not " .. R.STATE_HEAD end
  if lines[#lines] ~= R.STATE_TAIL then return nil, "the tail line is missing (a half-written file)" end
  local cap = R.maxStep(cfg)
  local steps, n = {}, 0
  for i = 2, #lines - 1 do
    local key, step = lines[i]:match("^(%-?%d+:%-?%d+:%-?%d+:%-?%d+)=(%d+)$")
    if not key then key, step = lines[i]:match("^(unknown)=(%d+)$") end
    if not key or #step > 6 or steps[key] then return nil, "line " .. i .. " is not a clan counter" end
    n = n + 1
    if n > R.MAX_CLANS then return nil, "more than " .. R.MAX_CLANS .. " clans" end
    steps[key] = math.min(math.tointeger(tonumber(step)), cap)
  end
  return steps
end

-- ---------------------------------------------------------------- boss level and goons

local function topLevels(levels, n)
  local list = {}
  for _, l in ipairs(levels or {}) do
    if type(l) == "number" and l >= 1 then list[#list + 1] = l end
  end
  table.sort(list, function(a, b) return a > b end)
  local out = {}
  for i = 1, math.min(n, #list) do out[i] = list[i] end
  return out
end
R.topLevels = topLevels

-- The strongest share of a list of Pal levels: floor(count * percent / 100) of them, at least 1 (when there is any), strongest first.
function R.palSample(levels, percent)
  local list = topLevels(levels, #(levels or {}))
  if #list == 0 then return {} end
  local n = math.max(1, math.floor(#list * percent / 100))
  return topLevels(list, n)
end

-- inp: players (levels), pals (levels of the Pals sampled: the pooled Palbox and party of the raiding players, or the base's workers),
-- palShare (percent of `pals` kept, strongest first; nil = the TOP_PALS strongest, the base-worker sample), baseLevel, minLevel,
-- maxLevel (a number), levelBonus (the boss level bonus, percent; nil = 0). One pooled average of the players and the sampled Pals,
-- plus the base level as a percentage, plus levelBonus percent, rounded to nearest, then clamped. Returns the level and a detail table, or nil and a reason when nothing could be read.
function R.bossLevel(inp)
  local pool = {}
  local players = topLevels(inp.players, 1000)
  for _, l in ipairs(players) do pool[#pool + 1] = l end
  local pals
  if inp.palShare then pals = R.palSample(inp.pals, inp.palShare) else pals = topLevels(inp.pals, R.TOP_PALS) end
  for _, l in ipairs(pals) do pool[#pool + 1] = l end
  if #pool == 0 then return nil, "no player level and no Pal level could be read" end
  local sum = 0
  for _, l in ipairs(pool) do sum = sum + l end
  local avg = sum / #pool
  local pct = (type(inp.baseLevel) == "number" and inp.baseLevel > 0) and inp.baseLevel or 0
  local bonus = type(inp.levelBonus) == "number" and inp.levelBonus or 0
  local raw = avg * (1 + pct / 100) * (1 + bonus / 100)
  local level = math.tointeger(math.floor(raw + 0.5))
  local clamped
  if level < inp.minLevel then level, clamped = inp.minLevel, "min" end
  if type(inp.maxLevel) == "number" and inp.maxLevel >= 1 and level > inp.maxLevel then level, clamped = inp.maxLevel, "max" end
  return level, { average = avg, percent = pct, bonus = bonus, raw = raw, players = #players, pals = #pals, palTop = pals, clamped = clamped }
end

-- The ceiling: config.maxLevel is honoured as it is, ABOVE the game's own cap too (PK: up to 100). 0 means the game's cap
-- (when it is readable), else the fallback. Returns the ceiling and where it came from.
function R.ceiling(cfg, gameCap)
  if cfg.maxLevel > 0 then return cfg.maxLevel, "config.maxLevel" end
  if gameCap then return gameCap, "game cap" end
  return cfg.fallbackMaxLevel, "config.fallbackMaxLevel (the game's cap could not be read)"
end

-- Goons are the members from slot 2 on. levels[i] is the level of slot i (a number, or nil when unreadable).
-- Returns the list of { slot, from, to } to write: a goon below target is raised, none is lowered.
function R.goonRaises(levels, count, target, from)
  local out = {}
  for slot = from or 2, count do
    local l = levels[slot]
    if type(l) == "number" and l < target then out[#out + 1] = { slot = slot, from = l, to = target } end
  end
  return out
end

-- ---------------------------------------------------------------- more raiders per wave

R.RAID_CAP = 40   -- a wave never holds more raiders than this, whatever the settings say
R.SIZE_MIN, R.SIZE_MAX = 50, 300   -- an enhanced raid's extra size, in percent: its floor and the highest raidSizeMax

-- How much an enhanced raid grows, rolled ONCE per raid: a whole percent, uniform from +50 up to `max` (raidSizeMax, kept
-- between 50 and 300). rng() gives a number from 0 up to 1 (not reached).
function R.rollExtra(max, rng)
  if type(max) ~= "number" or max ~= max then max = 100 end
  max = math.floor(max)
  if max < R.SIZE_MIN then max = R.SIZE_MIN elseif max > R.SIZE_MAX then max = R.SIZE_MAX end
  return R.SIZE_MIN + R.pickIndex(rng(), max - R.SIZE_MIN + 1) - 1
end

-- The multiplier of an extra size in percent: +100 -> 2.0.
function R.sizeMultiplier(extra) return 1 + extra / 100 end

-- The growth with the raid's level (the game draws that level from the base): 1 at level 20 and below, 1.5 at 35, 2 at 50, 3 at
-- 80 and above. nil or a level that is not a number: 1 (nothing is known, nothing grows).
function R.raidFactor(avgLevel)
  if type(avgLevel) ~= "number" or avgLevel ~= avgLevel then return 1.0 end
  local g = (avgLevel - 20) / 30
  if g < 0 then g = 0 elseif g > 2 then g = 2 end
  return 1.0 + g
end

-- The factor of the level growth: R.raidFactor of the wave's average level when raidGrowth is on, else 1.
function R.growthFactor(growthOn, avgLevel)
  if not growthOn then return 1.0 end
  return R.raidFactor(avgLevel)
end

-- How many members a wave of n (the game's own) holds: round(n x m x growth factor), never below n, never above R.RAID_CAP
-- (a wave the game made larger than the cap is left as it is). m is the raid's multiplier (1.5 to 4, rolled once);
-- growthOn adds the factor of the wave's average level. Returns the target, the factor used (1 with growth off) and whether the
-- cap cut the number.
function R.raidTarget(n, m, growthOn, avgLevel)
  if type(n) ~= "number" or n < 1 then return n, 1.0, false end
  local factor = R.growthFactor(growthOn, avgLevel)
  local want = math.tointeger(math.floor(n * (type(m) == "number" and m or 1) * factor + 0.5 + 1e-9)) or n
  local capped = want > R.RAID_CAP and n < R.RAID_CAP
  if want > R.RAID_CAP then want = R.RAID_CAP end
  if want < n then want = n end
  return want, factor, capped
end

-- HOW MANY ALPHAS a raid of Pals brings, by chance from its size (PK, 2026-12-13): x = m x the level factor; the whole part is
-- sure and one more comes with the probability of the rest (x 1.7: one, and a 70% chance of a second), 1 to 4. One rng() draw,
-- only when there is a rest to play (x 2.0 or x 4.0 draw nothing; neither does x 1 or less). Returns the count and a table
-- { x, base, chance, roll } (roll nil when nothing was drawn) for the log.
function R.alphaCountFor(m, growthFactor, rng)
  local x = (type(m) == "number" and m or 1) * (type(growthFactor) == "number" and growthFactor or 1)
  local base = math.tointeger(math.floor(x + 1e-9)) or 1
  local rest = x - base
  if rest < 1e-9 then rest = 0 end
  local info = { x = x, base = base, chance = rest }
  if x <= 1 + 1e-9 then info.base, info.chance = 1, 0; return 1, info end
  if base >= 4 then info.base, info.chance = 4, 0; return 4, info end
  local n = base
  if rest > 0 then
    info.roll = rng()
    if info.roll < rest then n = n + 1 end
  end
  return n, info
end

-- The source slot (1 to n) of the k-th added raider: the game's members in turn, from the first.
function R.growSource(n, k)
  return ((k - 1) % n) + 1
end

-- ---------------------------------------------------------------- loot

-- Horizontal distance in cm, and whether it is within radius. A missing position is never "near".
function R.within(a, b, radius)
  if type(a) ~= "table" or type(b) ~= "table" then return false end
  if type(a.x) ~= "number" or type(a.y) ~= "number" or type(b.x) ~= "number" or type(b.y) ~= "number" then return false end
  local d = math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2)
  return d <= radius, d
end

-- ---------------------------------------------------------------- the announcement

-- The text of the boss-wave announcement: "Tower Boss Raid: <boss name> leads the <faction> raid". The boss name comes from
-- config.bossNames (the boss id itself when the table has no line for it); the faction is the word parsed from the raid's group
-- name. Both are checked to plain printable words, so nothing but the two names can enter the text. Returns the text, or nil
-- and a reason when a part is not usable.
function R.announceText(cfg, bossId, faction)
  if not R.validId(bossId) then return nil, "the boss id is not a valid name" end
  if type(faction) ~= "string" or not faction:match("^%w+$") then return nil, "the faction is not a plain word" end
  local name = cfg.bossNames and cfg.bossNames[bossId] or bossId
  return "Tower Boss Raid: " .. name .. " leads the " .. faction .. " raid"
end

-- What a developer's `announce <text>` may carry: printable ASCII only, 1 to 200 characters (the loader passes it on as it is).
function R.validAnnounceText(text)
  return type(text) == "string" and #text >= 1 and #text <= 200 and text:match("^[\32-\126]+$") ~= nil
end

-- ---------------------------------------------------------------- the beaten-boss gate

-- A tower name as the flag may spell it: lower case, anything up to a last "::" removed ("EPalBossType::GrassBoss"), and the game's
-- own prefix BOSS_BATTLE_NAME_ removed, so "BOSS_BATTLE_NAME_GrassBoss" and "GrassBoss" are one key.
function R.normKey(s)
  if type(s) ~= "string" then return "" end
  local k = (s:lower():gsub("^.*::", ""):gsub("^%s+", ""):gsub("%s+$", ""))
  local pre = R.TOWER_PREFIX:lower()
  if k:sub(1, #pre) == pre then k = k:sub(#pre + 1) end
  return k
end

-- The spellings that mean "this boss was beaten": the config's tower names for it, and its own character id.
function R.wantedKeys(cfg, bossId)
  local set = {}
  for _, k in ipairs(cfg.towerKeys and cfg.towerKeys[bossId] or {}) do set[R.normKey(k)] = true end
  set[R.normKey(bossId)] = true
  return set
end

-- Every spelling the mod knows for any tower: the game's enum, the config's names, the mapped boss ids.
function R.allTowerKeys(cfg)
  local set = {}
  for _, k in ipairs(R.KNOWN_TOWER_KEYS) do set[R.normKey(k)] = true end
  for boss, list in pairs(cfg.towerKeys or {}) do
    set[R.normKey(boss)] = true
    for _, k in ipairs(list) do set[R.normKey(k)] = true end
  end
  for _, id in pairs(cfg.bosses or {}) do set[R.normKey(id)] = true end
  return set
end

-- One player's TowerBossDefeatFlag as a list of { key, value } (value a boolean), against the keys that mean "this boss".
-- true: an entry of the wanted key is true. false: no wanted key is true AND every key in the flag is one the mod knows
-- (the flag is empty, or holds only wanted keys and keys of other towers) AND every entry of the flag was read. nil + why + kind:
-- the flag could not be read, or it holds ANY key the mod does not recognise and no wanted key is true (kind "unknown": "not
-- beaten" cannot then be told from "keyed another way"; the game's expedition table spells towers DefeatVolcanoBoss,
-- DefeatDarkIslandBoss: the flag may too), or `unreadable` entries (their Key or Value could not be read) were left out and no
-- wanted key is true (kind "unreadable": the entry left out may be the wanted tower, so "no" would be silent).
function R.beatenFrom(flags, want, all, unreadable)
  if type(flags) ~= "table" then return nil, "no flag list", "flags" end
  local unknown
  for _, f in ipairs(flags) do
    local k = R.normKey(f.key)
    if want[k] then
      if f.value == true then return true end
    elseif not all[k] then
      unknown = unknown or k
    end
  end
  if unknown then return nil, "unknown key in the flag: the mod cannot tell \"not beaten\" from \"keyed another way\"", "unknown" end
  if type(unreadable) == "number" and unreadable > 0 then
    return nil, "unreadable entry in the flag: the mod cannot tell \"not beaten\" from an entry it could not read", "unreadable"
  end
  return false
end

-- The gate's answer from what was read about the connected players. entries: one per connected player, { clan, beaten }:
-- clan "member" (of the raided base's clan), "other" or nil (could not be read); beaten true, false or nil (only read for a
-- member). clanKnown: the raided base's own clan could be read. Returns "yes" (an online member has beaten the boss), "no"
-- (every online member was read and none has; no member online is a "no" too) or "unreadable" (a step failed and nobody
-- said yes), and the counts { online, yes, no, unknown }.
function R.gateDecide(entries, clanKnown)
  local c = { online = 0, yes = 0, no = 0, unknown = 0 }
  for _, e in ipairs(entries or {}) do
    if e.clan == "member" then
      c.online = c.online + 1
      if e.beaten == true then c.yes = c.yes + 1
      elseif e.beaten == false then c.no = c.no + 1
      else c.unknown = c.unknown + 1 end
    elseif e.clan == nil then
      c.unknown = c.unknown + 1
    end
  end
  if c.yes > 0 then return "yes", c end
  if not clanKnown or c.unknown > 0 then return "unreadable", c end
  return "no", c
end

-- ---------------------------------------------------------------- the loot table (loot.lua)

R.BRACKET_MIN, R.BRACKET_MAX = 20, 100
R.CARD_PREFIX, R.BOOK_PREFIX = "SkillCard_", "WorkSuitability_AddTicket_"
local LINE_MAX = 1000000

-- The bracket of a boss level: the tens of the level, from 20 to 100 (below 20 uses 20, above 100 uses 100).
function R.bracketOf(level)
  local b = math.tointeger(math.floor(level / 10) * 10) or R.BRACKET_MIN
  if b < R.BRACKET_MIN then b = R.BRACKET_MIN end
  if b > R.BRACKET_MAX then b = R.BRACKET_MAX end
  return b
end

-- One line { item, min, max [, chance] } of loot.lua, checked. Returns the kept line, or nil and a reason.
local function checkLine(e, withChance, exists)
  if type(e) ~= "table" or not validId(e.item) then return nil, "no valid item id" end
  local mn = math.tointeger(e.min == nil and 1 or e.min)
  local mx = math.tointeger(e.max == nil and (mn or 1) or e.max)
  if not mn or not mx or mn < 1 or mx < mn or mx > LINE_MAX then
    return nil, e.item .. ": min and max must be whole numbers, 1 <= min <= max <= " .. LINE_MAX
  end
  local chance = 1.0
  if withChance then
    chance = e.chance == nil and 1.0 or e.chance
    if type(chance) ~= "number" or chance ~= chance or chance < 0 or chance > 1 then return nil, e.item .. ": chance must be a number from 0 to 1" end
  end
  local ok = exists(e.item)
  if ok == false then return nil, "item " .. e.item .. " is not a row of the item table" end
  if ok ~= true then return nil, e.item .. ": the item table cannot be read" end
  return { item = e.item, min = mn, max = mx, chance = chance }
end

local function checkList(list, withChance, exists, label, notes)
  local out = {}
  if list ~= nil and type(list) ~= "table" then notes[#notes + 1] = label .. " dropped: not a list"; return out end
  for i, e in ipairs(list or {}) do
    local line, why = checkLine(e, withChance, exists)
    if line then out[#out + 1] = line else notes[#notes + 1] = label .. " line " .. i .. " dropped: " .. why end
  end
  return out
end

local function checkChance(v, label, notes)
  if v == nil then return nil end
  if type(v) ~= "number" or v ~= v or v < 0 or v > 1 then notes[#notes + 1] = label .. " dropped: a chance is a number from 0 to 1"; return nil end
  return v
end

-- The loot table of loot.lua, checked. raw = { brackets = { [20] = { always, soul, extra, book, card }, ... },
-- bosses = { <boss id> = { cards = { names }, books = { names }, lotus = { item ids } } } }. exists(id) -> true, false or nil (the item table
-- cannot be read). An item id the table does not confirm drops ITS LINE only (never the table). Returns the plan and notes:
-- plan.brackets[b] = { always = {lines}, soul = {options}, extra = {lines with chance}, book = chance or nil,
-- card = { n, chance } or nil, lotus = chance or nil }, plan.bosses[id] = { cards = { id or false, ... }, books = { ids },
-- lotus = { ids } }, plan.lines (the item lines kept: the sure, one-of and extra lines, and the cards, books and Lotus of the bosses).
function R.checkLootTable(raw, exists)
  local notes = {}
  local plan = { brackets = {}, bosses = {}, lines = 0 }
  if type(raw) ~= "table" then notes[#notes + 1] = "loot table dropped: loot.lua does not return a table"; return plan, notes end
  for b, e in pairs(type(raw.brackets) == "table" and raw.brackets or {}) do
    local label = "loot bracket " .. tostring(b)
    if math.type(b) ~= "integer" or b < R.BRACKET_MIN or b > R.BRACKET_MAX or b % 10 ~= 0 then
      notes[#notes + 1] = label .. " dropped: a bracket is 20, 30 ... 100"
    elseif type(e) ~= "table" then
      notes[#notes + 1] = label .. " dropped: not a table"
    else
      local kept = {
        always = checkList(e.always, false, exists, label .. " always", notes),
        soul = checkList(e.soul, false, exists, label .. " one-of", notes),
        extra = checkList(e.extra, true, exists, label .. " extra", notes),
        book = checkChance(e.book, label .. " book", notes),
        lotus = checkChance(e.lotus, label .. " lotus", notes),
      }
      if type(e.card) == "table" then
        local n = math.tointeger(e.card.n)
        local chance = checkChance(e.card.chance, label .. " card", notes)
        if n and n >= 1 and n <= 3 and chance then
          kept.card = { n = n, chance = chance }
        else
          notes[#notes + 1] = label .. " card dropped: n is 1, 2 or 3 and the chance a number from 0 to 1"
        end
      end
      plan.brackets[b] = kept
      plan.lines = plan.lines + #kept.always + #kept.soul + #kept.extra
    end
  end
  local ids = {}
  for id in pairs(type(raw.bosses) == "table" and raw.bosses or {}) do ids[#ids + 1] = tostring(id) end
  table.sort(ids)
  for _, id in ipairs(ids) do
    local e = raw.bosses[id]
    local label = "loot boss " .. id
    if not validId(id) or type(e) ~= "table" then
      notes[#notes + 1] = label .. " dropped: not a valid boss entry"
    else
      local entry = { cards = {}, books = {}, lotus = {} }
      for n = 1, 3 do
        local name = type(e.cards) == "table" and e.cards[n] or nil
        local line, why = nil, "no card name"
        if validId(name) then line, why = checkLine({ item = R.CARD_PREFIX .. name }, false, exists) end
        if line then entry.cards[n] = line.item else
          entry.cards[n] = false
          notes[#notes + 1] = label .. " card " .. n .. " dropped: " .. why
        end
      end
      for i, name in ipairs(type(e.books) == "table" and e.books or {}) do
        local line, why = nil, "no book name"
        if validId(name) then line, why = checkLine({ item = R.BOOK_PREFIX .. name }, false, exists) end
        if line then entry.books[#entry.books + 1] = line.item else notes[#notes + 1] = label .. " book " .. i .. " dropped: " .. why end
      end
      for n = 1, 3 do if entry.cards[n] then plan.lines = plan.lines + 1 end end
      for i, id2 in ipairs(type(e.lotus) == "table" and e.lotus or {}) do
        local line, why = nil, "no item id"
        if validId(id2) then line, why = checkLine({ item = id2 }, false, exists) end
        if line then entry.lotus[#entry.lotus + 1] = line.item else notes[#notes + 1] = label .. " lotus " .. i .. " dropped: " .. why end
      end
      plan.lines = plan.lines + #entry.books + #entry.lotus
      plan.bosses[id] = entry
    end
  end
  return plan, notes
end

local function count(line, rng)
  local n = line.min
  if line.max > line.min then n = line.min + math.floor(rng() * (line.max - line.min + 1)) end
  if n > line.max then n = line.max end
  return math.tointeger(n)
end

local function hit(chance, rng)
  return chance >= 1 or (chance > 0 and rng() < chance)
end

local function pick(n, rng)
  if n == 1 then return 1 end
  local i = 1 + math.floor(rng() * n)
  if i > n then i = n end
  return i
end

-- One player's rolls for one boss death: the list of { item, count }. The draw order is fixed: the sure lines in table
-- order (one draw each for a count that is not fixed), the one-of line (a pick when it has 2 options or more, then its count),
-- the extra lines (a hit, then a count), the work book (one hit, then a pick when the boss has two books), the skill card
-- (one hit), then the Lotus (one hit, then a pick when the boss has two or more). A boss the table does not know has no book,
-- no card and no Lotus.
function R.rollBracket(plan, bossId, bracket, rng)
  local out = {}
  local b = plan and plan.brackets[bracket]
  if not b then return out end
  for _, line in ipairs(b.always) do out[#out + 1] = { item = line.item, count = count(line, rng) } end
  if #b.soul > 0 then
    local line = b.soul[pick(#b.soul, rng)]
    out[#out + 1] = { item = line.item, count = count(line, rng) }
  end
  for _, line in ipairs(b.extra) do
    if hit(line.chance, rng) then out[#out + 1] = { item = line.item, count = count(line, rng) } end
  end
  local boss = plan.bosses[bossId]
  if b.book and boss and #boss.books > 0 and hit(b.book, rng) then
    out[#out + 1] = { item = boss.books[pick(#boss.books, rng)], count = 1 }
  end
  if b.card and boss and boss.cards[b.card.n] and hit(b.card.chance, rng) then
    out[#out + 1] = { item = boss.cards[b.card.n], count = 1 }
  end
  if b.lotus and boss and #boss.lotus > 0 and hit(b.lotus, rng) then
    out[#out + 1] = { item = boss.lotus[pick(#boss.lotus, rng)], count = 1 }
  end
  return out
end

-- THE ALPHA'S BONUS (PK, 2026-12-06: "more Parts + Precious"): a second copy of the alpha's own map drop, its rows of the
-- game's DT_PalDropItem (G.dropRows). rows: list of { id, level, lines }; itemExists(id) -> true/false/nil. Returns the plan
-- { byId = id -> rows sorted by level, lines = n } and notes (a line whose item is not a row of the item table goes).
function R.alphaDropPlan(rows, itemExists)
  local plan, notes = { byId = {}, lines = 0 }, {}
  for _, r in ipairs(rows or {}) do
    local kept = {}
    for _, l in ipairs(r.lines or {}) do
      local mn, mx = math.tointeger(l.min), math.tointeger(l.max)
      if itemExists(l.item) == false then
        notes[#notes + 1] = "alpha drop of " .. r.id .. ": item " .. l.item .. " is not a row of the item table, left out"
      elseif type(l.rate) == "number" and l.rate > 0 and mn and mx and mn >= 0 and mx >= mn then
        kept[#kept + 1] = { item = l.item, chance = math.min(l.rate, 100) / 100, min = mn, max = mx }
      end
    end
    if #kept > 0 then
      local list = plan.byId[r.id] or {}
      list[#list + 1] = { level = r.level or 0, lines = kept }
      table.sort(list, function(a, b) return a.level < b.level end)
      plan.byId[r.id] = list
      plan.lines = plan.lines + #kept
    end
  end
  return plan, notes
end

-- The drop row of an alpha for a level: the highest row level at or below it, else its lowest (how the game picks among an
-- id's rows is inferred, not read). Returns the row { level, lines } or nil.
function R.dropFor(plan, id, level)
  local list = plan and plan.byId[id]
  if not list then return nil end
  local best = list[1]
  for _, r in ipairs(list) do if type(level) == "number" and r.level <= level then best = r end end
  return best
end

-- One roll of a drop row: each line on its own chance, its count between min and max.
function R.rollDrop(row, rng)
  local out = {}
  for _, line in ipairs(row and row.lines or {}) do
    if hit(line.chance, rng) then
      local n = count(line, rng)
      if n > 0 then out[#out + 1] = { item = line.item, count = n } end
    end
  end
  return out
end

-- The loot bonus: every amount times (1 + bonus%), rounded to nearest, never fewer than rolled. Chances were rolled already.
function R.boostLoot(rolled, bonus)
  if type(bonus) ~= "number" or bonus <= 0 then return rolled end
  local out = {}
  for i, r in ipairs(rolled) do
    out[i] = { item = r.item, count = math.max(r.count, math.tointeger(math.floor(r.count * (1 + bonus / 100) + 0.5)) or r.count) }
  end
  return out
end

function R.lootText(rolled)
  local t = {}
  for _, r in ipairs(rolled) do t[#t + 1] = r.item .. " x" .. r.count end
  return table.concat(t, ", ")
end

-- ---------------------------------------------------------------- the settings of a world (the World Settings page)

-- The seventeen settings a world may carry, in the order of the page. A slider holds a whole number from min to max, in steps of
-- `step`; a switch holds true or false and is written 1 or 0 in the file. `off` marks a slider whose 0 reads "Off".
R.WORLD_FIELDS = {
  { key = "chanceStartPercent", kind = "slider", min = 0, max = 100, step = 1, unit = "%" },
  { key = "chanceStepPercent", kind = "slider", min = 0, max = 40, step = 1, unit = "%", off = true },
  { key = "maxBossLevel", kind = "slider", min = 20, max = 120, step = 5, unit = "" },
  { key = "bossLevelBonus", kind = "slider", min = 0, max = 100, step = 5, unit = "%", plus = true },   -- the boss level bonus (cfg.levelBonus)
  { key = "requireBeaten", kind = "switch" },
  { key = "announce", kind = "switch" },
  { key = "bossCancelPercent", kind = "slider", min = 100, max = 1000, step = 10, unit = "%" },
  { key = "randomBoss", kind = "switch" },   -- On: bossChoice "random" (any boss the guild has beaten), Off: "faction" (the raid's own region)
  -- the raid crew and the loot (PK, 2026-12-07: "Player will fucking love customisations"; the bodies row taken off the
  -- same day: "remove it to not have way to much options", bodySeconds stays in config.lua)
  { key = "alphaChancePercent", kind = "slider", min = 0, max = 100, step = 1, unit = "%" },   -- cfg.alphaChance x 100
  { key = "alphasAnyRegion", kind = "switch" },   -- cfg.alphasAnyRegion
  { key = "raiseEscort", kind = "switch" },   -- cfg.raiseGoons (PK: "Goon level and boss level separated with a checkmark")
  { key = "enhancedChancePercent", kind = "slider", min = 0, max = 100, step = 5, unit = "%" },   -- cfg.enhancedChance x 100: a raid with more raiders
  { key = "raidSizeMaxPercent", kind = "slider", min = 50, max = 300, step = 10, unit = "%", plus = true },   -- cfg.raidSizeMax: how far an enhanced raid may grow, rolled once between +50 and this
  { key = "raidGrowth", kind = "switch" },   -- cfg.raidGrowth: an enhanced raid also grows with the raid's level
  { key = "enhancedBoss", kind = "switch" },   -- cfg.enhancedBoss: a boss raid (tower boss or alphas) is always enhanced; Off: it rolls the enhanced chance like any raid
  { key = "fightBack", kind = "switch" },
  { key = "lootBonusPercent", kind = "slider", min = 0, max = 200, step = 10, unit = "%", plus = true },   -- cfg.lootBonus
}
R.WORLDS_HEAD = "; Reprisal: the settings of each world, written by the World Settings page. Keep this file when updating the mod."
R.MAX_WORLDS = 200

-- A world's key: the name of its save folder, 32 hexadecimal characters, in upper case. nil for anything else, so a path, a
-- newline or a made-up name never becomes a section of the file.
function R.worldKey(s)
  if type(s) == "string" and #s == 32 and s:match("^%x+$") then return s:upper() end
  return nil
end

local function finite(v) return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge end

-- A slider's value: inside its range and on one of its steps, a whole number.
local function snap(f, v)
  if v < f.min then v = f.min elseif v > f.max then v = f.max end
  local n = f.min + math.floor((v - f.min) / f.step + 0.5) * f.step
  if n > f.max then n = f.max end
  return math.tointeger(n) or f.min
end

-- What the page shows for a world that has no settings of its own: the values of config.lua, as the page can hold them.
-- A ceiling of 0 in config.lua means the game's own cap, which reads 80.
function R.worldField(key)
  for _, f in ipairs(R.WORLD_FIELDS) do if f.key == key then return f end end
end

function R.worldDefaults(cfg)
  local F = R.worldField
  return {
    chanceStartPercent = snap(F("chanceStartPercent"), (cfg.chanceStart or 0) * 100),
    chanceStepPercent = snap(F("chanceStepPercent"), (cfg.chanceStep or 0) * 100),
    maxBossLevel = snap(F("maxBossLevel"), (cfg.maxLevel or 0) > 0 and cfg.maxLevel or 80),
    bossLevelBonus = snap(F("bossLevelBonus"), cfg.levelBonus or DEFAULTS.levelBonus),
    requireBeaten = cfg.requireBeaten == true,
    announce = cfg.announce == true,
    bossCancelPercent = snap(F("bossCancelPercent"), cfg.bossCancelPercent or DEFAULTS.bossCancelPercent),
    randomBoss = cfg.bossChoice == "random",
    alphaChancePercent = cfg.alphas == false and 0 or snap(F("alphaChancePercent"), (cfg.alphaChance or DEFAULTS.alphaChance) * 100),   -- alphas = false reads 0%
    alphasAnyRegion = cfg.alphasAnyRegion ~= false,
    raiseEscort = cfg.raiseGoons ~= false,
    enhancedChancePercent = snap(F("enhancedChancePercent"), (cfg.enhancedChance or DEFAULTS.enhancedChance) * 100),
    raidSizeMaxPercent = snap(F("raidSizeMaxPercent"), cfg.raidSizeMax or DEFAULTS.raidSizeMax),
    raidGrowth = cfg.raidGrowth == true,
    enhancedBoss = cfg.enhancedBoss ~= false,
    fightBack = cfg.fightBack ~= false,
    lootBonusPercent = snap(F("lootBonusPercent"), cfg.lootBonus or DEFAULTS.lootBonus),
  }
end

-- One world's seventeen values, each of them valid: a value that is missing or of the wrong kind takes the default.
function R.worldClean(values, defaults)
  values = type(values) == "table" and values or {}
  local out = {}
  for _, f in ipairs(R.WORLD_FIELDS) do
    local v = values[f.key]
    if f.kind == "slider" then
      out[f.key] = finite(v) and snap(f, v) or defaults[f.key]
    elseif type(v) == "boolean" then
      out[f.key] = v
    elseif finite(v) then
      out[f.key] = v ~= 0
    else
      out[f.key] = defaults[f.key]
    end
  end
  return out
end

-- The file's text -> { [world key] = { key = number } } and the number of worlds. A line that is not a world heading or one of
-- the seventeen keys with a whole number is passed over, and so is everything under a heading that is not a world key. nil and a
-- reason only when the file holds more worlds than the mod will keep. One old key is kept in mind: alphaCount=0 of the older page
-- ("Alphas per raid: Off") reads as an alpha chance of 0% (the new "off"), whatever alphaChancePercent says; the third result is
-- the number of worlds converted so (the caller says so once for each, never with the world's key).
function R.parseWorlds(text)
  if type(text) ~= "string" then return nil, "not a text" end
  local known = {}
  for _, f in ipairs(R.WORLD_FIELDS) do known[f.key] = true end
  local worlds, n, section = {}, 0, nil
  local oldCount = {}   -- world key -> the alphaCount of the older page
  for raw in (text .. "\n"):gmatch("([^\n]*)\n") do
    local line = raw:gsub("\r$", "")
    local head = line:match("^%[([^%]]*)%]%s*$")
    if head then
      section = R.worldKey(head)
      if section and not worlds[section] then
        n = n + 1
        if n > R.MAX_WORLDS then return nil, "more than " .. R.MAX_WORLDS .. " worlds" end
        worlds[section] = {}
      end
    elseif section then
      local k, v = line:match("^(%w+)%s*=%s*(%-?%d+)%s*$")
      if k and known[k] then worlds[section][k] = math.tointeger(tonumber(v))
      elseif k == "alphaCount" then oldCount[section] = math.tointeger(tonumber(v)) end
    end
  end
  local converted = 0
  for key, count in pairs(oldCount) do
    if count == 0 then
      worlds[key].alphaChancePercent = 0
      converted = converted + 1
    end
  end
  return worlds, n, converted
end

-- { [world key] = the seventeen clean values } -> the file's text: the worlds in key order, the keys in the order of the page.
function R.worldsText(worlds)
  local ids = {}
  for id in pairs(worlds) do ids[#ids + 1] = id end
  table.sort(ids)
  local out = { R.WORLDS_HEAD, "" }
  for _, id in ipairs(ids) do
    out[#out + 1] = "[" .. id .. "]"
    for _, f in ipairs(R.WORLD_FIELDS) do
      local v = worlds[id][f.key]
      out[#out + 1] = f.key .. "=" .. (f.kind == "switch" and (v and "1" or "0") or string.format("%d", v))
    end
    out[#out + 1] = ""
  end
  return table.concat(out, "\n")
end

-- A world's seventeen values as the raid code reads them. The ceiling never goes under the floor of config.lua (minLevel); config.lua's
-- raidSizeMax of 0 (the config-only "no raid is enhanced") stays 0 whatever the world's row says.
function R.worldOverlay(base, values)
  return {
    chanceStart = values.chanceStartPercent / 100,
    chanceStep = values.chanceStepPercent / 100,
    maxLevel = math.max(values.maxBossLevel, base.minLevel or 0),
    levelBonus = values.bossLevelBonus,
    requireBeaten = values.requireBeaten,
    announce = values.announce,
    bossCancelPercent = values.bossCancelPercent,
    bossChoice = values.randomBoss and "random" or "faction",
    alphaChance = values.alphaChancePercent / 100,
    alphasAnyRegion = values.alphasAnyRegion,
    raiseGoons = values.raiseEscort,
    enhancedChance = values.enhancedChancePercent / 100,
    raidSizeMax = (base.raidSizeMax or 1) <= 0 and 0 or values.raidSizeMaxPercent,   -- config.lua's 0 (no raid is enhanced) wins in every world
    raidGrowth = values.raidGrowth,
    enhancedBoss = values.enhancedBoss,
    fightBack = values.fightBack,
    lootBonus = values.lootBonusPercent,
  }
end

-- How a value reads on the page and in the log: "5%", "100", "+25%" for a bonus, "Off" for a slider at 0 that can be off,
-- "On" / "Off" for a switch.
function R.worldShow(f, v)
  if f.kind == "switch" then return v and "On" or "Off" end
  if f.off and v == 0 then return "Off" end
  return (f.plus and "+" or "") .. string.format("%d", v) .. f.unit
end

function R.worldLine(values)
  local function show(key) return R.worldShow(R.worldField(key), values[key]) end
  return string.format("boss chance after a boss raid %s, %s gained per raid, highest boss level %s, boss level bonus %s, beaten bosses only %s, boss raid message %s, boss raid cancel price %s, random boss %s, alpha chance %s, alphas from any region %s, escort at your level %s, enhanced raid chance %s, enhanced raid size up to %s, enhanced raid grows with the base %s, enhanced boss raids %s, raiders fight back %s, loot bonus %s",
    show("chanceStartPercent"), show("chanceStepPercent"), show("maxBossLevel"), show("bossLevelBonus"),
    show("requireBeaten"), show("announce"), show("bossCancelPercent"), show("randomBoss"),
    show("alphaChancePercent"), show("alphasAnyRegion"), show("raiseEscort"), show("enhancedChancePercent"), show("raidSizeMaxPercent"), show("raidGrowth"), show("enhancedBoss"), show("fightBack"), show("lootBonusPercent"))
end

return R
