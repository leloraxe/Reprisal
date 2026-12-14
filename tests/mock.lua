-- A mock of the UE4SS 2281fa31 Lua globals and of a small Palworld raid world, enough to run the real
-- Scripts/main.lua out of game. It reproduces the loader traps the mod must respect:
--   * a TArray read beyond #arr grows the array (counted in .grew);  * FName `==` raises;
--   * a ForEach / ForEachRow callback that returns anything raises;  * timer delays must be integers;
--   * RegisterHook raises when the function is not loaded;  * Name fields only take FName userdata;
--   * the banned timers (LoopAsync, ExecuteWithDelay, ExecuteAsync) raise;  * a DataTable write raises.
local M = {}

local GLOBALS = { "FName", "StaticFindObject", "FindAllOf", "FindFirstOf", "RegisterHook", "NotifyOnNewObject",
  "LoopInGameThreadWithDelay", "ExecuteInGameThreadWithDelay", "CancelDelayedAction", "StaticConstructObject",
  "LoopAsync", "ExecuteWithDelay", "ExecuteAsync", "print", "FText" }
local realPrint, realOpen, realTime, realRandom, realRename = print, io.open, os.time, math.random, os.rename

M.printed, M.writes, M.forbidden, M.opened = {}, {}, {}, {}
M.clock = 1000000
-- Reads of the named properties are counted while M.watch(names) is on: the tests of the gate use it to show that the clan
-- and the record are never read inside a hook frame.
M.watchHits = {}
function M.watch(list)
  M.watching, M.watchHits = {}, {}
  for _, k in ipairs(list) do M.watching[k] = true end
end
function M.unwatch() M.watching = nil end

local function note(list, what) list[#list + 1] = what end

-- ---------------------------------------------------------------- FName

local FNameMT = {
  __index = { ToString = function(self) return self._s end, GetComparisonIndex = function(self) return #self._s end },
  __eq = function() error("FName == must never be used (the loader's __eq pushes no boolean)") end,
}
local function fname(s) return setmetatable({ _s = s }, FNameMT) end
M.fname = fname
local function isFName(v) return type(v) == "table" and getmetatable(v) == FNameMT end

-- ---------------------------------------------------------------- typed structs (rows, members)

local function typed(kinds, values, tag)
  return setmetatable({ _k = kinds, _v = values, _tag = tag }, {
    __index = function(s, k) return rawget(s, "_v")[k] end,
    __newindex = function(s, k, v)
      local kind = rawget(s, "_k")[k]
      if not kind then error("Was unable to retrieve property " .. tostring(k)) end
      if kind == "name" and not isFName(v) then error("FName userdata needed for " .. k) end
      if kind == "int" and math.type(v) ~= "integer" then error("integer needed for " .. k) end
      note(M.writes, (rawget(s, "_tag") or "struct") .. "." .. k .. "=" .. (isFName(v) and v:ToString() or tostring(v)))
      rawget(s, "_v")[k] = v
    end,
  })
end

local function member(id, level, otomo)
  return typed({ CharacterID = "name", Level = "int", Otomo = "name" },
    { CharacterID = fname(id), Level = level, Otomo = fname(otomo or "no") }, "member")
end

local function tarray(items, factory)
  local a = { _items = items or {}, grew = 0 }
  return setmetatable(a, {
    __len = function(s) return #rawget(s, "_items") end,
    __index = function(s, k)
      if type(k) == "number" then
        if k < 1 or math.type(k) ~= "integer" then error("TArray index out of range") end
        local items = rawget(s, "_items")
        if k > #items then
          for i = #items + 1, k do
            items[i] = (factory or function() return member("None", 0) end)()
            rawset(s, "grew", rawget(s, "grew") + 1)
          end
        end
        return items[k]
      end
      return nil
    end,
  })
end

local function tmap(pairsList)
  local m = { _pairs = pairsList or {} }
  m.ForEach = function(self, fn)
    for _, kv in ipairs(self._pairs) do
      local k, v = kv[1], kv[2]
      local r = fn({ get = function() return k end }, { get = function() return v end })
      if r ~= nil then error("ForEach callback returned a value: the Lua stack is corrupted") end
    end
  end
  return setmetatable(m, { __len = function(s) return #s._pairs end })
end

-- ---------------------------------------------------------------- objects

local nextAddr = 0x1000
local objMethods = {
  IsValid = function(self) return rawget(self, "_alive") ~= false end,
  IsValidField = function(self) return true end,
  HasAnyFlags = function(self, f) return ((rawget(self, "_flags") or 0) & f) ~= 0 end,
  IsA = function(self, name) return (rawget(self, "_isa") or {})[name] == true end,
  GetClass = function(self)
    local c = rawget(self, "_class")
    return { GetFName = function() return fname(c or "Object") end }
  end,
  GetAddress = function(self) return rawget(self, "_addr") end,
}
local PLACEHOLDER = setmetatable({}, { __index = function(s, k)
  if k == "IsValid" or k == "IsValidField" then return function() return false end end
  return nil
end })

local function newObject(class, props, opts)
  opts = opts or {}
  nextAddr = nextAddr + 16
  local o = { _class = class, _addr = nextAddr, _flags = opts.flags or 0, _isa = opts.isa or {}, _alive = true, _p = {} }
  for k, v in pairs(props or {}) do o._p[k] = v end
  return setmetatable(o, {
    __index = function(s, k)
      if M.watching and M.watching[k] then M.watchHits[#M.watchHits + 1] = k end
      local p = rawget(s, "_p")[k]
      if p ~= nil then return p end
      if objMethods[k] ~= nil then return objMethods[k] end
      if type(k) == "string" and k:sub(1, 1):match("%u") then return PLACEHOLDER end
      return nil
    end,
    __newindex = function(s, k, v)
      note(M.writes, class .. "." .. k .. "=" .. tostring(v))
      rawget(s, "_p")[k] = v
    end,
  })
end
M.newObject = newObject

local function invalidObject()
  return setmetatable({ _alive = false }, { __index = function(s, k) return objMethods[k] end })
end

-- ---------------------------------------------------------------- data tables (read only)

local function newTable(rows, order)
  local dt = { _rows = rows, _order = order }
  return setmetatable(dt, {
    __index = function(s, k)
      if k == "FindRow" then
        return function(self, name)
          if type(name) ~= "string" then error("FindRow needs a string name") end
          return rawget(self, "_rows")[name]
        end
      elseif k == "ForEachRow" then
        return function(self, fn)
          for _, name in ipairs(rawget(self, "_order")) do
            local r = fn(name, rawget(self, "_rows")[name])
            if r ~= nil then error("ForEachRow callback returned a value: the Lua stack is corrupted") end
          end
        end
      elseif k == "AddRow" or k == "RemoveRow" or k == "EmptyTable" or k == "SetRow" then
        return function() M.forbidden[#M.forbidden + 1] = k; error(k .. " must never be called") end
      end
      return objMethods[k]
    end,
    __newindex = function(s, k) M.forbidden[#M.forbidden + 1] = "table write " .. tostring(k); error("a DataTable is never written") end,
  })
end

-- A row of the raid table: GroupName is an FName, Wave an int, and the five kinds of member A..E as the game spells them
-- (CharactorID_<k> sic, Otomo_<k> names, Number_<k> and LevelMin_<k> ints; "no" and 0 for an empty kind). kinds = { {id, otomo,
-- number, level}, ... } (up to five). Writing any field is recorded and refused.
local function raidRow(name, group, wave, kinds)
  local v = { GroupName = fname(group), Wave = wave }
  for i, k in ipairs({ "A", "B", "C", "D", "E" }) do
    local kd = kinds and kinds[i]
    v["CharactorID_" .. k] = fname(kd and kd[1] or "no")
    v["Otomo_" .. k] = fname(kd and kd[2] or "no")
    v["Number_" .. k] = kd and kd[3] or 0
    v["LevelMin_" .. k] = kd and kd[4] or 0
  end
  local row = typed({}, v, "DT_PalInvader[" .. name .. "]")
  return row
end

-- ---------------------------------------------------------------- the world

local here = debug.getinfo(1, "S").source:gsub("^@", ""):match("^(.*)/[^/]*$") or "."
local invaderRows = dofile(here .. "/fixtures/invader_rows.lua")
M.invaderRows = invaderRows

local DEFAULT_BOSSES = { "GYM_ElecPanda", "GYM_LilyQueen", "GYM_ThunderDragonMan", "GYM_Horus", "GYM_BlackGriffon", "GYM_MoonQueen", "GYM_SnowTigerBeastman" }
local PATHS = {
  invader = "/Game/Pal/DataTable/Invader/DT_PalInvader.DT_PalInvader",
  monsters = "/Game/Pal/DataTable/Character/DT_PalMonsterParameter.DT_PalMonsterParameter",
  monstersCommon = "/Game/Pal/DataTable/Character/DT_PalMonsterParameter_Common.DT_PalMonsterParameter_Common",
  items = "/Game/Pal/DataTable/Item/DT_ItemDataTable.DT_ItemDataTable",
  itemsCommon = "/Game/Pal/DataTable/Item/DT_ItemDataTable_Common.DT_ItemDataTable_Common",
}
local HOOK_BASE = "/Game/Pal/Blueprint/Incident/Invader/BP_PalIncidentInvaderBase.BP_PalIncidentInvaderBase_C"
local HOOK_ENEMY = "/Game/Pal/Blueprint/Incident/Invader/BP_PalIncidentInvaderEnemy.BP_PalIncidentInvaderEnemy_C"
M.WAVE_PATH = HOOK_BASE .. ":DummyActorSetLoaction"
M.INIT_PATH = HOOK_BASE .. ":OnInitialized"
M.DEAD_PATH = HOOK_ENEMY .. ":OnDeadEnemy"
M.HIT_PATH = "/Game/Pal/Blueprint/Component/DamageReaction/BP_AIADamageReaction.BP_AIADamageReaction_C:OnEachDamage"

local function tableOf(names)
  local rows, order = {}, {}
  for _, n in ipairs(names) do rows[n] = typed({}, { x = 1 }, "row"); order[#order + 1] = n end
  return newTable(rows, order)
end

-- opts: bosses (list of monster ids that exist), items (list), cap (CharacterMaxLevel or false), functions (false = none loaded),
--       flags (hook path -> function flags), noItemTable, noMonsterTable,
--       alphaIds (list of BOSS_ ids that exist in the monster table; none by default: a raid of Pals is then only counted),
--       dropRows, noDropTable (the game's drop table of the alphas, see below),
--       noKinds (group -> true: the rows of that group list no member), rowKinds (row name -> kinds, replaces the fixture's), rowWaves (row name -> its Wave, replaces the fixture's)
-- Pal slots from a list of levels (a number = a readable Pal, false = an empty slot, "bad" = a slot whose parameter cannot be read).
function M.palSlots(list)
  local slots = {}
  for _, lv in ipairs(list or {}) do
    local handle
    if lv == false then
      handle = nil
    elseif lv == "bad" then
      handle = newObject("PalIndividualCharacterHandle", { TryGetIndividualParameter = function() return invalidObject() end })
    else
      local param = newObject("PalIndividualCharacterParameter", { GetLevel = function() return lv end })
      handle = newObject("PalIndividualCharacterHandle", { TryGetIndividualParameter = function() return param end })
    end
    slots[#slots + 1] = newObject("PalIndividualCharacterSlot", { Handle = handle })
  end
  return slots
end
local function slotArray(list)
  return tarray(M.palSlots(list), function() return newObject("PalIndividualCharacterSlot", {}) end)
end

function M.newWorld(opts)
  opts = opts or {}
  local w = { byClass = {}, paths = {}, hooks = {}, functions = {}, incidents = {}, bases = {}, players = {}, managerCalls = {}, grants = {}, cards = {}, lifespans = {}, fades = {} }

  function w.add(classes, obj)
    if type(classes) == "string" then classes = { classes } end
    for _, c in ipairs(classes) do
      w.byClass[c] = w.byClass[c] or {}
      table.insert(w.byClass[c], obj)
    end
    return obj
  end

  -- tables
  local rows, order = {}, {}
  w.groupOfRow = {}
  for _, r in ipairs(invaderRows) do
    local kinds = r[4]
    if opts.noKinds and opts.noKinds[r[2]] then kinds = nil end
    if opts.rowKinds and opts.rowKinds[r[1]] then kinds = opts.rowKinds[r[1]] end
    local wave = opts.rowWaves and opts.rowWaves[r[1]] or r[3]
    rows[r[1]] = raidRow(r[1], r[2], wave, kinds)
    order[#order + 1] = r[1]
    w.groupOfRow[r[1]] = r[2]
  end
  w.invader = newTable(rows, order)
  w.paths[PATHS.invader] = w.invader
  if not opts.noMonsterTable then
    local ids = {}
    for _, b in ipairs(opts.bosses or DEFAULT_BOSSES) do ids[#ids + 1] = b end
    ids[#ids + 1] = "SheepBall"
    for _, a in ipairs(opts.alphaIds or {}) do ids[#ids + 1] = a end   -- alpha Pals (BOSS_ ids) that exist in the monster table
    w.monsters = tableOf(ids)
    w.paths[PATHS.monsters] = w.monsters
    w.paths[PATHS.monstersCommon] = tableOf({ "Anubis" })
  end
  -- the game's drop table (DT_PalDropItem): for each alpha id a row "<id>000" of level 0 that gives its Ancient Civilization Parts
  -- (PalCrystal_Ex, 100%, 3-5) and a Precious item (PalItem_ToSell_01, 100%, 3-5), its species part at rate 0, the rest None,
  -- as the 1.0.5 dump has them; opts.dropRows (name -> { id, level, { {item, rate, min, max}, ... } }) adds or replaces; noDropTable
  if not opts.noDropTable then
    local rows, order = {}, {}
    local function addDrop(name, id, level, lines)
      local v = { CharacterID = fname(id), Level = level }
      for i = 1, 10 do
        local l = lines[i]
        v["ItemId" .. i] = fname(l and l[1] or "None")
        v["Rate" .. i] = l and l[2] or 0.0
        v["min" .. i] = l and l[3] or 0
        v["Max" .. i] = l and l[4] or 0
      end
      if not rows[name] then order[#order + 1] = name end
      rows[name] = typed({}, v, "DT_PalDropItem[" .. name .. "]")
    end
    addDrop("SheepBall000", "SheepBall", 0, { { "Wool", 100.0, 1, 2 } })   -- a plain Pal's row, never read
    for _, a in ipairs(opts.alphaIds or {}) do
      addDrop(a .. "000", a, 0, { { "PalCrystal_Ex", 100.0, 3, 5 }, { "PalItem_ToSell_01", 100.0, 3, 5 }, { "Meat", 0.0, 1, 1 } })
    end
    for name, r in pairs(opts.dropRows or {}) do addDrop(name, r[1], r[2], r[3]) end
    w.paths["/Game/Pal/DataTable/Character/DT_PalDropItem.DT_PalDropItem"] = newTable(rows, order)
  end
  if not opts.noItemTable then
    w.items = tableOf(opts.items or { "PalSphere", "Money", "ExpBoost_01", "Wood" })
    w.paths[PATHS.items] = w.items
    w.paths[PATHS.itemsCommon] = tableOf({ "Stone" })
  end

  -- game setting (level cap)
  if opts.cap ~= false then
    w.setting = newObject("PalGameSetting", { CharacterMaxLevel = opts.cap or 65 })
    w.add("PalGameSetting", w.setting)
  end

  -- the game's announcement function (UPalUtility.SendSystemAnnounce) on its default object, and the game state used as world
  -- context. w.announces lists the calls: { text, ctx (class name), inFrame (a hook callback was running) }.
  w.announces = {}
  if not opts.noUtility then
    w.utility = newObject("PalUtility", {
      SendSystemAnnounce = function(self, ctx, text)
        if type(text) ~= "string" then error("SendSystemAnnounce needs a string") end
        if opts.announceFail then error("SendSystemAnnounce raised") end
        w.announces[#w.announces + 1] = { text = text, ctx = (ctx and ctx._class) or "?", inFrame = M.inFrame == true }
      end,
    })
    w.paths["/Script/Pal.Default__PalUtility"] = w.utility
  end
  if not opts.noGameState then
    w.gameState = newObject("PalGameStateInGame", {})
    w.add("PalGameStateInGame", w.gameState)
  end

  -- manager with observers
  w.manager = newObject("BP_PalInvaderManager_C", {
    RequestIncidentInvaderEnemy = function(self, g, obs) w.managerCalls[#w.managerCalls + 1] = { name = "RequestIncidentInvaderEnemy", gid = g, obs = obs }; return true end,
    Observers = tmap({}),
  })
  w.add({ "BP_PalInvaderManager_C", "PalInvaderManager" }, w.manager)

  -- hooks: functions (UFunction objects)
  function w.addFunction(path, flags)
    local f = newObject("Function", { GetFunctionFlags = function() return flags end })
    w.paths[path] = f
    w.functions[path] = f
    return f
  end
  if opts.functions ~= false then
    for _, p in ipairs({ M.INIT_PATH, M.WAVE_PATH, M.DEAD_PATH, M.HIT_PATH }) do w.addFunction(p, (opts.flags or {})[p] or 0x820000) end
  end

  -- bases. level, pos {x,y,z}, workers = list of levels (a number = a readable Pal, false = an empty slot,
  -- "bad" = a slot whose parameter cannot be read), noDirector / noContainer = a failing step.
  function w.addBase(o)
    o = o or {}
    local i = #w.bases + 1
    local g = { A = o.guid or (100 + i), B = 2, C = 3, D = 4 }
    local pos = o.pos or { x = 0.0, y = 0.0, z = 0.0 }
    local slots = M.palSlots(o.workers)
    local container = newObject("PalIndividualCharacterContainer", { SlotArray = tarray(slots, function() return newObject("PalIndividualCharacterSlot", {}) end) })
    local director = newObject("PalBaseCampWorkerDirector", { CharacterContainer = (not o.noContainer) and container or nil })
    local props = {
      -- the clan that owns the base (a guid); group = false leaves the field out, group = "zero" gives the empty guid
      GroupIdBelongTo = (o.group ~= false) and (o.group == "zero" and { A = 0, B = 0, C = 0, D = 0 } or { A = o.group or 700, B = 7, C = 7, D = 7 }) or nil,
      GetId = function() return { A = g.A, B = g.B, C = g.C, D = g.D } end,
      GetTransform = function() return { Translation = { X = pos.x, Y = pos.y, Z = pos.z } } end,
      GetLevel = function() return o.level or 22 end,
      WorkerDirector = (not o.noDirector) and director or nil,
    }
    local b = newObject("PalBaseCampModel", props)
    rawget(b, "_p").slots = container.SlotArray
    rawget(b, "_p").gid = g
    w.bases[i] = b
    w.add("PalBaseCampModel", b)
    return b
  end

  -- The tower names a default player has beaten: the seven mapped bosses of config.lua, spelled as the game's enum EPalBossType
  M.ALL_TOWERS = { ElectricBoss = true, ForestBoss = true, GrassBoss = true, DesertBoss = true, SnowBoss = true, SakurajimaBoss = true, VikingBoss = true }

  -- players: level, pos {x,y,z} (nil = unreadable position), name.
  -- guild: the guild's group id (default 700, the default base's clan); guild = false leaves GuildBelongTo out;
  -- guildFail = "id" gives a guild object without a readable ID.
  -- towers: map tower name -> beaten (default: all seven mapped towers beaten); recordFail = "record" | "flag" | "items" removes a step
  -- of RecordData.TowerBossDefeatFlag.Items; itemFail = true gives items whose Key cannot be read.
  function w.addPlayer(o)
    o = o or {}
    -- grantLost = true: the game answers success and the items never reach the inventory; countFail = true: no CountItemNum
    local counts = {}
    local invFns = {
      AddItem_ServerInternal = function(self, n, count, passive, delay, notify)
        if not isFName(n) then error("FName needed") end
        if not o.grantLost then counts[n:ToString()] = (counts[n:ToString()] or 0) + count end
        w.grants[#w.grants + 1] = { item = n:ToString(), count = count }
        return o.grantCode or 0
      end,
    }
    if not o.countFail then
      invFns.CountItemNum = function(self, n)
        if not isFName(n) then error("FName needed") end
        return counts[n:ToString()] or 0
      end
    end
    local inv = newObject("PalPlayerInventoryData", invFns)
    local st = newObject("PalPlayerState", { InventoryData = inv, PlayerUId = { A = 9, B = 9, C = 9, D = 9 },
      PlayerNamePrivate = o.name or "SecretPlayerName", AccountName = "SecretAccount", CachedPlayerLocation = o.pos and { X = o.pos.x, Y = o.pos.y, Z = o.pos.z } or nil })
    -- the item log card (a Client function): recorded in w.cards with its player; noItemLog = true leaves it out
    if not o.noItemLog then
      rawget(st, "_p").AddItemGetLog_ToClient = function(self, data, delay)
        if type(data) ~= "table" or not isFName(data.StaticItemId) or type(data.Num) ~= "number" then error("FPalStaticItemIdAndNum needed") end
        if type(delay) ~= "number" then error("DelayTime needed") end
        w.cards[#w.cards + 1] = { state = self, item = data.StaticItemId:ToString(), count = data.Num, delay = delay }
      end
    end
    -- Pals of the player (supposed paths, class map only). box = levels of PalStorage.TargetContainer.SlotArray (see M.palSlots);
    -- cached = true (the non-empty slots of box) or a list of levels: PalStorage.CachedNonEmptySlots_InServer; dim = levels in the
    -- Dimensional Pal Storage (PalStorage.PalDimensionStorage: it must never be read); party = levels in OtomoData.CharacterContainer;
    -- partyById = levels of a party container found by OtomoData.OtomoCharacterContainerId in the container manager's map.
    -- boxFail = "storage" | "target" | "array" removes a step of the Palbox; partyFail = "data" | "id" | "manager" | "missing" a step of the party.
    if o.box or o.cached or o.dim then
      local ps = { }
      if o.boxFail ~= "target" then
        ps.TargetContainer = newObject("PalIndividualCharacterContainer", { SlotArray = (o.boxFail ~= "array") and slotArray(o.box or {}) or nil })
      end
      if o.cached then
        local list = o.cached
        if list == true then
          list = {}
          for _, lv in ipairs(o.box or {}) do if lv ~= false then list[#list + 1] = lv end end
        end
        ps.CachedNonEmptySlots_InServer = tarray(M.palSlots(list), function() return newObject("PalIndividualCharacterSlot", {}) end)
      end
      if o.dim then
        ps.PalDimensionStorage = newObject("PalPlayerDataPalDimensionStorage", { SlotArray = slotArray(o.dim), CachedNonEmptySlots_InServer = slotArray(o.dim) })
      end
      if o.boxFail ~= "storage" then rawget(st, "_p").PalStorage = newObject("PalPlayerDataPalStorage", ps) end
    end
    if o.party or o.partyById then
      local od = {}
      if o.partyFail ~= "data" then
        if o.party then
          od.CharacterContainer = newObject("PalIndividualCharacterContainer", { SlotArray = slotArray(o.party) })
        else
          local id = { A = 40 + #w.players, B = 5, C = 6, D = 7 }
          if o.partyFail ~= "id" then od.OtomoCharacterContainerId = { ID = id } end
          if o.partyFail ~= "manager" then
            if not w.containerManager then
              w.containerManager = newObject("PalCharacterContainerManager", { ContainerMap_InServer = tmap({}) })
              w.add("PalCharacterContainerManager", w.containerManager)
            end
            if o.partyFail ~= "missing" then
              local map = rawget(w.containerManager, "_p").ContainerMap_InServer
              map._pairs[#map._pairs + 1] = { { ID = id }, newObject("PalIndividualCharacterContainer", { SlotArray = slotArray(o.partyById) }) }
            end
          end
        end
        rawget(st, "_p").OtomoData = newObject("PalPlayerOtomoData", od)
      end
    end
    -- clan and record (supposed paths, class map only)
    if o.guild ~= false then
      local gp = { ID = (o.guildFail ~= "id") and { A = o.guild or 700, B = 7, C = 7, D = 7 } or nil }
      rawget(st, "_p").GuildBelongTo = newObject("PalGroupGuild", gp)
    end
    local function buildRecord(towers)
      if o.recordFail == "record" then return nil end
      local names, items = {}, {}
      for k in pairs(towers) do names[#names + 1] = k end
      table.sort(names)
      for _, k in ipairs(names) do
        items[#items + 1] = newObject("PalPlayerRecordDataRepInfoThreadSafe_BoolVal", { Key = (not o.itemFail) and fname(k) or nil, Value = towers[k] })
      end
      local rp = {}
      if o.recordFail ~= "flag" then
        rp.TowerBossDefeatFlag = { Items = (o.recordFail ~= "items") and tarray(items, function() return newObject("PalPlayerRecordDataRepInfoThreadSafe_BoolVal", {}) end) or nil }
      end
      -- alphas: map key -> defeated, the field alphas' flag (NormalBossDefeatFlag); left out when not given
      if o.alphas then
        local an, ai = {}, {}
        for k in pairs(o.alphas) do an[#an + 1] = k end
        table.sort(an)
        for _, k in ipairs(an) do ai[#ai + 1] = newObject("PalPlayerRecordDataRepInfoThreadSafe_BoolVal", { Key = fname(k), Value = o.alphas[k] }) end
        rp.NormalBossDefeatFlag = { Items = tarray(ai, function() return newObject("PalPlayerRecordDataRepInfoThreadSafe_BoolVal", {}) end) }
      end
      return newObject("PalPlayerRecordData", rp)
    end
    rawget(st, "_p").RecordData = buildRecord(o.towers or M.ALL_TOWERS)
    -- stale = "inactive" | "orphan": the object of a player who is NOT really connected (his client dropped; the server still holds
    -- the state, and maybe his old character). "inactive": the state says bIsInactive = true. "orphan": no flag, but no
    -- PalPlayerController holds it. Neither has a controller. noChar = true: a state with no character at all.
    -- controllerFail = true: the controller's PlayerState cannot be read (the game's own list is then not usable).
    -- noController = true: the world has no PalPlayerController for him (a mock of the older tests).
    if o.stale == "inactive" then rawget(st, "_p").bIsInactive = true end
    local pc
    if not o.stale and not o.noController then
      pc = newObject("PalPlayerController", { PlayerState = (not o.controllerFail) and st or nil })
      w.add("PalPlayerController", pc)
    end
    local comp = newObject("PalCharacterParameterComponent", { GetLevel = function() return o.level or 30 end })
    local props = { CharacterParameterComponent = comp, CachedPlayerState = (not o.noState) and st or nil, Controller = pc }
    if o.logoutController then props.Controller = newObject("PalLogoutPlayerController", {}) end
    if o.pos then props.K2_GetActorLocation = function() return { X = o.pos.x, Y = o.pos.y, Z = o.pos.z } end end
    local ch = newObject("PalPlayerCharacter", props)
    w.add("PalPlayerState", st)
    if not o.noChar then w.add("PalPlayerCharacter", ch) end
    local p = { state = st, char = ch, counts = counts, controller = pc }
    function p.setTowers(map) rawget(st, "_p").RecordData = buildRecord(map) end
    w.players[#w.players + 1] = p
    return p
  end

  -- an incident. row: wave-1 row name; invaderType 1 raid, 2 negotiator; members = { {id, level}, ... }; base
  function w.newIncident(o)
    o = o or {}
    local members = {}
    for _, m in ipairs(o.members or {}) do members[#members + 1] = member(m[1], m[2]) end
    w.incidentN = (w.incidentN or 0) + 1
    local objName = o.name or ("BP_PalIncidentInvaderEnemy_C_" .. (2147480000 + w.incidentN))
    local inc = newObject("BP_PalIncidentInvaderEnemy_C", {
      InvaderMember = tarray(members),
      -- lateRow: the game has not chosen the row yet (the real log reads "chosen=None" at OnInitialized): M.choose sets it
      ChosenInvaderDataRowName = fname(o.lateRow and "None" or (o.row or "139")),
      InvaderType = o.invaderType or 1,
      -- the engine's own object name, SpawnedCount (0 at a wave start) and MemberCount, and the handle list, which the
      -- real log shows empty at the first wave of a raid (see M.refill)
      GetFName = function(self) return fname(objName) end,
      SpawnedCount = 0,
      MemberCount = #members,
      IndividualHandleList = tarray({}),
      _refills = 0,
      GetTargetCampModel = function(self) return o.base or w.bases[1] end,
    }, { isa = { ["/Script/Pal.PalInvaderIncidentBase"] = true } })
    w.incidents[#w.incidents + 1] = inc
    w.add({ "PalInvaderIncidentBase", "BP_PalIncidentInvaderEnemy_C" }, inc)
    return inc
  end

  -- The engine hands a NEW incident object the address of a collected one: same address, another object name, and the
  -- old object is gone. Returns the new incident.
  function w.reuseAddress(old, o)
    local n = w.newIncident(o)
    rawset(n, "_addr", rawget(old, "_addr"))
    rawset(old, "_alive", false)
    for _, c in ipairs({ "PalInvaderIncidentBase", "BP_PalIncidentInvaderEnemy_C" }) do
      local keep = {}
      for _, x in ipairs(w.byClass[c]) do if x ~= old then keep[#keep + 1] = x end end
      w.byClass[c] = keep
    end
    return n
  end

  -- The negotiator (the game's BP_PalIncidentInvaderVisitorNPC): a visitor incident (InvaderType 2) whose MemberController holds an AI
  -- controller, whose pawn carries a PalNegotiatorComponent (found by GetComponentByClass, as the game's own Blueprints do) with the
  -- price in InvaderCancelCost. o: base, cost (default 6000), late (the character stands only after w.spawnNegotiator), finishFail,
  -- noPawn. w.finished lists the incident's Finish calls, w.destroyed the K2_DestroyActor calls ({ inFrame }).
  w.finished, w.destroyed, w.negotiators = {}, {}, {}
  w.negotiatorClass = newObject("Class", {})
  w.paths["/Script/Pal.PalNegotiatorComponent"] = w.negotiatorClass
  function w.spawnNegotiator(inc, o)
    o = o or {}
    local comp = newObject("PalNegotiatorComponent", { InvaderCancelCost = o.cost or 6000, DestroyBeforeInvadeSeconds = 30.0, FadeOutDestroyDelaySeconds = 5.0 })
    local pawn = newObject("BP_NPC_Negotiator", {
      GetComponentByClass = function(self, cls) if cls == w.negotiatorClass then return comp end; return invalidObject() end,
      K2_DestroyActor = function(self) w.destroyed[#w.destroyed + 1] = { inFrame = M.inFrame == true }; rawset(self, "_alive", false) end,
    })
    if o.ignoreWrite then getmetatable(comp).__newindex = function() end end   -- a write to the price changes nothing
    local ctl = newObject("PalNPCController", { K2_GetPawn = function() return (not o.noPawn) and pawn or invalidObject() end })
    local p = rawget(inc, "_p")
    p.MemberController = tarray({ ctl })
    w.negotiators[#w.negotiators + 1] = { comp = comp, pawn = pawn, inc = inc }
    return comp, pawn
  end
  function w.newVisitor(o)
    o = o or {}
    local inc = w.newIncident({ invaderType = 2, row = o.row or "None", members = { { "U_Negotiator", 10 } }, base = o.base, name = o.name })
    local p = rawget(inc, "_p")
    p.MemberController = tarray({})
    p.Finish = function(self)
      w.finished[#w.finished + 1] = { inFrame = M.inFrame == true }
      if o.finishFail then error("Finish raised") end
    end
    local comp, pawn
    if not o.late then comp, pawn = w.spawnNegotiator(inc, o) end
    return inc, comp, pawn
  end
  -- the incident is over: it is no longer found by FindAllOf
  function w.removeIncident(inc)
    rawset(inc, "_alive", false)
    for _, c in ipairs({ "PalInvaderIncidentBase", "BP_PalIncidentInvaderEnemy_C" }) do
      local keep = {}
      for _, x in ipairs(w.byClass[c] or {}) do if x ~= inc then keep[#keep + 1] = x end end
      w.byClass[c] = keep
    end
  end

  -- A raid's PalInvaderInfo (WaveMax, CurrentWave, BaseCampId), a witness: the mod never writes it (the waves are the game's own).
  -- o: base (default the first), waveMax (default 3), asManager (the manager's InvaderInfo points at it).
  -- w.infoWrites lists every write made to it ({ field, value, inFrame }); a write is applied, so a test sees what it did.
  w.infoWrites = {}
  function w.addInvaderInfo(o)
    o = o or {}
    local base = o.base or w.bases[1]
    local g = rawget(base, "_p").gid
    local info = newObject("PalInvaderInfo", { BaseCampId = { A = g.A, B = g.B, C = g.C, D = g.D }, WaveMax = o.waveMax or 3,
      CurrentWave = 1, InvadeGrade = 3, bIsFirstWaveStarted = true })
    getmetatable(info).__newindex = function(self, k, v)
      w.infoWrites[#w.infoWrites + 1] = { field = k, value = v, inFrame = M.inFrame == true }
      rawget(self, "_p")[k] = v
    end
    w.add("PalInvaderInfo", info)
    if o.asManager then rawget(w.manager, "_p").InvaderInfo = info end
    return info
  end

  -- a live character (a raider or the boss) in the world, as the follow-up scan sees it
  function w.spawnCharacter(id)
    local actor = w.deadInfo(id).SelfActor
    w.add({ "PalCharacter" }, actor)
    return actor
  end

  -- a dead character as the OnDeadEnemy hook gets it
  -- pos: where the dead raider lies (K2_GetActorLocation); none given, its place cannot be read
  function w.deadInfo(id, pos)
    local sp = { CharacterID = fname(id) }
    local ip = newObject("PalIndividualCharacterParameter", { SaveParameter = sp })
    local comp = newObject("PalCharacterParameterComponent", { IndividualParameter = ip })
    -- the game's visual effects of a character (AddVisualEffect: the effect id, then its parameter struct); w.noFade leaves none
    local vfx = not w.noFade and newObject("PalVisualEffectComponent", {
      AddVisualEffect = function(self, effect, params)
        if math.type(effect) ~= "integer" then error("AddVisualEffect needs an integer effect id") end
        if type(params) ~= "table" then error("AddVisualEffect needs its parameter struct") end
        w.fades[#w.fades + 1] = { id = id, effect = effect, inFrame = M.inFrame == true, after = #w.lifespans }
      end }) or nil
    local actor
    actor = newObject("BP_Character", { CharacterParameterComponent = comp, VisualEffectComponent = vfx,
      SetLifeSpan = function(self, seconds)
        if math.type(seconds) ~= "float" then error("SetLifeSpan needs a float") end
        w.lifespans[#w.lifespans + 1] = { id = id, seconds = seconds, inFrame = M.inFrame == true }
      end,
      K2_GetActorLocation = pos and function() return { X = pos.x, Y = pos.y, Z = pos.z } end or nil })
    return { DeadType = 1, SelfActor = actor }
  end

  return w
end

-- ---------------------------------------------------------------- globals

M.tmap = tmap

-- Refill an incident's member array the way the game does at the start of a wave: list of { id, level }.
-- The waves of a real raid are about a minute apart, so the game-thread timers queued so far run first. Like the real
-- log, the handle list is empty at the first wave of an incident and holds the previous wave's members afterwards
-- (opts.handles forces a length); SpawnedCount is 0.
function M.refill(inc, list, opts)
  M.runOnce()
  local p = rawget(inc, "_p")
  local old = rawget(p.InvaderMember, "_items")
  local ms = {}
  for _, m in ipairs(list) do ms[#ms + 1] = member(m[1], m[2]) end
  local handles = p._refills == 0 and 0 or #old
  if opts and opts.handles then handles = opts.handles end
  local hs = {}
  for i = 1, handles do hs[i] = {} end
  p.InvaderMember = tarray(ms)
  p.IndividualHandleList = tarray(hs)
  p.MemberCount = #ms
  p.SpawnedCount = 0
  p._refills = p._refills + 1
end

-- The game chooses the row of a raid just before its first wave (an incident made with lateRow = true has none until then).
function M.str(v) return v and v:ToString() or nil end   -- an FName's text
function M.choose(inc, row) rawget(inc, "_p").ChosenInvaderDataRowName = fname(row) end

-- n members of one id and level
function M.crowd(n, id, level)
  local l = {}
  for i = 1, n do l[i] = { id or "Male_Ninja01", level or 39 } end
  return l
end

local function param(v) return { get = function() return v end, Get = function() return v end } end
M.param = param

function M.install(w)
  M.printed, M.writes, M.forbidden, M.opened = {}, {}, {}, {}
  M.loops, M.once, M.delays, M.cancelled, M.hookRegs, M.registerFailures, M.timerReturns = {}, {}, {}, {}, {}, 0, 0
  local handleN = 0
  _G.FName = fname
  _G.print = function(...)
    local t = {}
    for i = 1, select("#", ...) do t[i] = tostring((select(i, ...))) end
    M.printed[#M.printed + 1] = table.concat(t, "\t")
  end
  _G.StaticFindObject = function(path) return w.paths[path] or invalidObject() end
  _G.FindAllOf = function(name)
    local l = w.byClass[name]
    if not l or #l == 0 then return nil end
    local copy = {}
    for i, o in ipairs(l) do copy[i] = o end
    return copy
  end
  _G.FindFirstOf = function(name) local l = w.byClass[name]; return l and l[1] or invalidObject() end
  _G.RegisterHook = function(path, a, b)
    local f = w.paths[path]
    if not f or not w.functions[path] then
      M.registerFailures = M.registerFailures + 1
      error("Tried to register a hook with Lua function 'RegisterHook' but no UFunction with the specified name was found.\nFunction Name: " .. path)
    end
    local flags = f:GetFunctionFlags()
    local rec = ((flags & 0x400) ~= 0) and { pre = a, post = b, native = true } or { cb = a, native = false }
    w.hooks[path] = w.hooks[path] or {}
    table.insert(w.hooks[path], rec)
    M.hookRegs[#M.hookRegs + 1] = path
    return #M.hookRegs * 2 - 1, #M.hookRegs * 2
  end
  -- The one class the mod may watch for is the game's World Settings screen; any other use stays forbidden.
  M.notifies = {}
  _G.NotifyOnNewObject = function(path, fn)
    if path ~= M.WATCHED or type(fn) ~= "function" then M.forbidden[#M.forbidden + 1] = "NotifyOnNewObject"; return end
    M.notifies[#M.notifies + 1] = fn
  end
  _G.FText = function(s)
    if type(s) ~= "string" then error("FText needs a string") end
    return { _ft = s }
  end
  _G.LoopInGameThreadWithDelay = function(ms, fn)
    if math.type(ms) ~= "integer" then error("No overload found for function 'LoopInGameThreadWithDelay' (delay " .. tostring(ms) .. ")") end
    handleN = handleN + 1
    M.delays[#M.delays + 1] = ms
    M.loops[handleN] = { ms = ms, fn = fn, active = true }
    return handleN
  end
  _G.ExecuteInGameThreadWithDelay = function(ms, fn)
    if math.type(ms) ~= "integer" then error("No overload found for function 'ExecuteInGameThreadWithDelay' (delay " .. tostring(ms) .. ")") end
    handleN = handleN + 1
    M.delays[#M.delays + 1] = ms
    M.once[#M.once + 1] = { ms = ms, fn = fn, handle = handleN }
    return handleN
  end
  _G.CancelDelayedAction = function(h)
    M.cancelled[#M.cancelled + 1] = h
    if M.loops[h] then M.loops[h].active = false end
  end
  for _, banned in ipairs({ "LoopAsync", "ExecuteWithDelay", "ExecuteAsync" }) do
    _G[banned] = function() M.forbidden[#M.forbidden + 1] = banned; error(banned .. " is banned on this loader") end
  end
  io.open = function(path, mode)
    M.opened[#M.opened + 1] = { path = tostring(path), mode = mode or "r" }
    return realOpen(path, mode)
  end
  os.time = function() return M.clock end
  -- M.winRename: os.rename refuses to replace an existing file, as Windows (and possibly Wine) does
  M.renames = {}
  os.rename = function(a, b)
    M.renames[#M.renames + 1] = { from = a, to = b }
    if M.winRename == "always" then return nil, "rename refused", 5 end   -- the platform never lets a rename through
    if M.winRename then
      local f = realOpen(b, "rb")
      if f then f:close(); return nil, b .. ": File exists", 17 end
    end
    return realRename(a, b)
  end
end

function M.reset()
  M.watching = nil
  for _, g in ipairs(GLOBALS) do _G[g] = nil end
  _G.print, io.open, os.time, math.random, os.rename = realPrint, realOpen, realTime, realRandom, realRename
end

-- Make math.random answer from a list (then 0.999 forever); returns a counter table.
function M.script(list)
  local c = { calls = 0 }
  math.random = function() c.calls = c.calls + 1; return list[c.calls] or 0.999 end
  return c
end

function M.runLoops(ms)
  local handles = {}
  for h, l in pairs(M.loops) do if l.active and l.ms == ms then handles[#handles + 1] = h end end
  table.sort(handles)
  for _, h in ipairs(handles) do
    local l = M.loops[h]
    if l.active then
      local ok, err = pcall(l.fn)
      if not ok then error("loop callback threw into the game thread: " .. tostring(err)) end
    end
  end
end

-- Run the pending one-shot timers (those registered before this call). With maxMs, only the timers whose delay is at
-- most maxMs run and the others stay pending. Returns how many ran.
function M.runOnce(maxMs)
  local list, keep, run = M.once, {}, {}
  for _, t in ipairs(list) do
    if maxMs == nil or t.ms <= maxMs then run[#run + 1] = t else keep[#keep + 1] = t end
  end
  M.once = keep
  for _, t in ipairs(run) do
    local res = table.pack(pcall(t.fn))
    if not res[1] then error("timer callback threw into the game thread: " .. tostring(res[2])) end
    if res.n > 1 then M.timerReturns = (M.timerReturns or 0) + 1 end
  end
  return #run
end

-- ---------------------------------------------------------------- harness

local function readLines(path)
  local out = {}
  local f = realOpen(path, "r")
  if not f then return out end
  for l in f:lines() do out[#out + 1] = l end
  f:close()
  return out
end

-- opts: world, config (Lua source of config.lua; default the real one with a chance of 1), reuse (the folder of an earlier boot), winRename, loot (Lua source of loot.lua), loot (Lua source of loot.lua), noTick, prepare(dir) (runs before the mod loads)
function M.boot(opts)
  opts = opts or {}
  M.reset()
  local modDir = os.getenv("REPRISAL_MOD") or error("REPRISAL_MOD not set")
  local tmpRoot = os.getenv("REPRISAL_TEST_TMP") or error("REPRISAL_TEST_TMP not set")
  M.caseN = (M.caseN or 0) + 1
  M.winRename = opts.winRename or false
  -- opts.reuse = the folder of an earlier boot: the same mod folder again, as after a server restart (state file and log stay)
  local dir = opts.reuse or string.format("%s/case%d", tmpRoot, M.caseN)
  if not opts.reuse then os.execute(string.format("rm -rf '%s' && mkdir -p '%s/Scripts' '%s/src' && cp '%s'/Scripts/*.lua '%s/Scripts/' && cp '%s'/src/*.lua '%s/src/' && cp '%s'/config.lua '%s'/loot.lua '%s'/alphas.lua '%s/'",
    dir, dir, dir, modDir, dir, modDir, dir, modDir, modDir, modDir, dir)) end
  if opts.reuse then
    -- the folder stays as the earlier boot left it
  elseif opts.config then
    local f = assert(realOpen(dir .. "/config.lua", "w"))
    f:write(opts.config)
    f:close()
  else
    -- the tests run with a chance of 1, no minimum level and the faction's own boss (bossChoice "faction", the first behaviour)
    -- unless a test sets its own: those rules have tests of their own, and the random mode's tests ask for it
    local f = assert(realOpen(dir .. "/config.lua", "r"))
    local text = f:read("a")
    f:close()
    f = assert(realOpen(dir .. "/config.lua", "w"))
    f:write("local cfg = (function()\n" .. text .. "\nend)()\ncfg.chanceStart = 1.0\ncfg.enhancedChance = 0.0\ncfg.raidSizeMax = 0\ncfg.minBossLevel = {}\ncfg.bossChoice = \"faction\"\nreturn cfg\n")
    f:close()
  end
  if opts.loot and not opts.reuse then   -- Lua source of loot.lua (default: the real one)
    local f = assert(realOpen(dir .. "/loot.lua", "w"))
    f:write(opts.loot)
    f:close()
  end
  if opts.alphasLua and not opts.reuse then   -- Lua source of alphas.lua (default: the real one)
    local f = assert(realOpen(dir .. "/alphas.lua", "w"))
    f:write(opts.alphasLua)
    f:close()
  end
  if opts.prepare then opts.prepare(dir) end   -- e.g. leave a log behind, as an earlier run would
  local w = opts.world or M.newWorld()
  M.install(w)
  M.clock = opts.clock or 1000000
  dofile(dir .. "/Scripts/main.lua")
  local h = { dir = dir, w = w, scripts = dir .. "/Scripts/" }
  M.loadHooks = #M.hookRegs
  if not opts.noTick then M.runOnce() end

  function h.lines() return readLines(dir .. "/reprisal.log") end
  function h.logText() return table.concat(h.lines(), "\n") end
  function h.linesWith(sub)
    local out = {}
    for _, l in ipairs(h.lines()) do if l:find(sub, 1, true) then out[#out + 1] = l end end
    return out
  end

  -- Fire a script hook the way the loader does: context first, then the parameters. Returns what the callback returned.
  function h.fire(path, ctx, ...)
    local list = w.hooks[path]
    assert(list, "no hook registered for " .. path)
    local res
    M.inFrame = true   -- a hook callback is running: the game's functions must not be called from here
    for _, rec in ipairs(list) do
      local args = { param(ctx) }
      for _, p in ipairs({ ... }) do args[#args + 1] = param(p) end
      res = table.pack(rec.cb(table.unpack(args)))
    end
    M.inFrame = false
    return res
  end
  -- A wave start: the hook runs, then the game thread's next tick runs the timers queued with delay 0 (a 15 s timer
  -- waits for the next wave or for M.runOnce()). h.dead leaves its timers pending, so a test can look between the
  -- death callback and the queued work.
  function h.wave(inc)
    local res = h.fire(M.WAVE_PATH, inc)
    M.runOnce(0)
    return res
  end
  -- OnInitialized: the hook runs, then the timers queued with delay 0 (the early preparation).
  function h.init(inc)
    local res = h.fire(M.INIT_PATH, inc)
    M.runOnce(0)
    return res
  end
  function h.dead(inc, id, pos) return h.fire(M.DEAD_PATH, inc, w.deadInfo(id, pos)) end
  function h.members(inc)
    local out = {}
    local arr = rawget(inc, "_p").InvaderMember
    for i, m in ipairs(rawget(arr, "_items")) do
      out[i] = rawget(m, "_v").CharacterID:ToString() .. "/" .. rawget(m, "_v").Level .. "/" .. rawget(m, "_v").Otomo:ToString()
    end
    return out
  end
  function h.memberLevels(inc)
    local out = {}
    for i, m in ipairs(rawget(rawget(inc, "_p").InvaderMember, "_items")) do out[i] = rawget(m, "_v").Level end
    return out
  end
  function h.arrayGrew(inc) return rawget(rawget(inc, "_p").InvaderMember, "grew") end

  -- Send one developer command through cmd.txt and tick the 1000 ms loop. Returns ok, text.
  function h.send(text, id)
    h.n = (h.n or 0) + 1
    id = id or ("t" .. h.n)
    local f = assert(realOpen(h.scripts .. "cmd.txt", "w"))
    f:write(id .. " " .. text .. "\n")
    f:close()
    M.runLoops(1000)
    for _, l in ipairs(readLines(h.scripts .. "reply.txt")) do
      if l:sub(1, #id + 1) == id .. " " then
        local status, body = l:match("^%S+ (%u+) ?(.*)$")
        return status == "OK", body
      end
    end
    return nil, "no reply"
  end
  return h
end

-- ---------------------------------------------------------------- the World Settings screen (title menu)

M.WATCHED = "/Script/Pal.PalUIWorldSettingBase"
local UI = "/Game/Pal/Blueprint/UI/"
M.MENU_CLASS = UI .. "UserInterface/Title/WBP_Title_WorldSettings.WBP_Title_WorldSettings_C"
M.ROW_CLASS = UI .. "UserInterface/Title/WBP_Title_WorldSettings_ListContent.WBP_Title_WorldSettings_ListContent_C"
M.OUTER_CLASS = UI .. "Title/WBP_WorldSetting.WBP_WorldSetting_C"
M.SLIDER_CLASS = UI .. "UserInterface/MainMenu/Option/WBP_OptionSettings_ListContentSlider.WBP_OptionSettings_ListContentSlider_C"
M.SETUP_PATH = M.MENU_CLASS .. ":Setup"
M.SLIDER_EVENT = M.ROW_CLASS .. ":BndEvt__WBP_Title_WorldSettings_ListContent_WBP_OptionSettings_ListContentSlider_K2Node_ComponentBoundEvent_8_OnValueChanged__DelegateSignature"
M.SWITCH_EVENT = M.ROW_CLASS .. ":BndEvt__WBP_Title_WorldSettings_ListContent_WBP_OptionSettings_ListContentSwitch_K2Node_ComponentBoundEvent_3_OnSwitcherChanged__DelegateSignature"
M.CONSTRUCT_PATH = M.ROW_CLASS .. ":Construct"
M.SAVED_PATH = M.OUTER_CLASS .. ":OnCompletedSaveSetting"
M.NEWGAME_PATH = M.OUTER_CLASS .. ":StartNewGame"
M.DISPLAY_PATHS = { M.SLIDER_CLASS .. ":AddConstantValue", M.SLIDER_CLASS .. ":AddPercent",
  M.SLIDER_CLASS .. ":BndEvt__WBP_OptionSettings_ListContentSlider_Slider_K2Node_ComponentBoundEvent_0_OnFloatValueChangedEvent__DelegateSignature" }
M.SCREEN_PATHS = { M.SETUP_PATH, M.SLIDER_EVENT, M.SWITCH_EVENT, M.CONSTRUCT_PATH, M.SAVED_PATH, M.NEWGAME_PATH,
  M.DISPLAY_PATHS[1], M.DISPLAY_PATHS[2], M.DISPLAY_PATHS[3] }
M.OPTION_SLIDER, M.OPTION_SWITCH = 0, 7   -- NewEnumerator0 (ValueRange) and NewEnumerator7 (OnOff) of the 1.0.5 game

-- The title menu's World Settings screen, as the mod meets it. The game loads the screen's classes when the player opens it
-- (s.load()): from then on its functions exist, and the game tells whoever watches for the screen. opts.native = { [path] =
-- true } makes that function a native one; opts.own = how many rows of its own the list holds (default 4), with the game's
-- "Enable Raid Events" row after the first opts.raidAt of them (default 2; false: the row is not in the list), and the game's
-- caution text right under it when opts.caution; opts.echo = how far from the value it was given a slider answers when it is
-- set up (default 0). Each of the game's rows has a slot of its own (padding and alignments), kept when it is moved.
-- s.open(directory, isNew) is the game setting the screen up for a world; s.move(key, value) is the player's hand on one of
-- the mod's rows; s.save(ok) is the game answering that the world's settings were saved; s.start() is "start the new world".
function M.settingsScreen(w, h, opts)
  opts = opts or {}
  local s = { made = {}, created = 0, byObj = {}, moves = 0 }
  local n = 0
  local function named(class, props)
    n = n + 1
    local name = class .. " /Engine/Transient.GameEngine_0:Screen." .. class .. "_" .. n
    props.GetFullName = function() return name end
    return newObject(class, props), name
  end
  local function textBlock()
    local t = {}
    t.obj = newObject("TextBlock", { SetText = function(self, ft)
      if type(ft) ~= "table" or ft._ft == nil then error("SetText needs an FText") end
      t.text = ft._ft
    end })
    return t
  end
  local function fireIfHooked(path, ctx, ...)
    if w.hooks[path] then h.fire(path, ctx, ...) end
  end
  local function newRow(optionType)
    local r = { setups = {}, onoffs = {} }
    r.title, r.value = textBlock(), textBlock()
    r.slider, r.sliderName = named("WBP_OptionSettings_ListContentSlider_C", { BP_PalTextBlock_Value = r.value.obj })
    r.obj, r.name = named("WBP_Title_WorldSettings_ListContent_C", {
      OptionType = optionType, Text_OptionTitle = r.title.obj, WBP_OptionSettings_ListContentSlider = r.slider,
      RemoveFromParent = function(self) s.unparent(self) end,
      SetToolTipText = function(self, ft) r.tip = ft._ft end,
      -- like the game's rows, a set-up call tells the row's listeners about the value it was given
      SetupIntValue = function(self, v, min, max)
        if math.type(v) ~= "integer" or math.type(min) ~= "integer" or math.type(max) ~= "integer" then error("SetupIntValue needs integers") end
        r.setups[#r.setups + 1] = { v, min, max }
        r.value.text = tostring(v)   -- the game's slider writes its bare number
        fireIfHooked(M.SLIDER_EVENT, self, v + (opts.echo or 0.0))   -- opts.echo: the slider answers a value a little off
      end,
      SetupOnOff = function(self, on)
        if type(on) ~= "boolean" then error("SetupOnOff needs a boolean") end
        r.onoffs[#r.onoffs + 1] = on
        fireIfHooked(M.SWITCH_EVENT, self, on)
      end,
    })
    s.byObj[r.obj] = r
    return r
  end
  s.children = {}
  local function slotOf(r)
    local slot = newObject("ScrollBoxSlot", {
      Padding = r.padding, HorizontalAlignment = r.horizontal, VerticalAlignment = r.vertical,
      SetPadding = function(_, pad) r.padding = pad end,
      SetHorizontalAlignment = function(_, a) r.horizontal = a end,
      SetVerticalAlignment = function(_, a) r.vertical = a end,
    })
    rawget(r.obj, "_p").Slot = slot
    return slot
  end
  function s.unparent(obj)
    for i, r in ipairs(s.children) do
      if r.obj == obj then
        table.remove(s.children, i); s.moves = s.moves + 1; rawget(obj, "_p").Slot = nil
        r.look = false   -- like the game: the lit/greyed animation's result is lost, NowEnabled is kept
        if r.lr then r.lr.bars = 0 end   -- the selector's Destruct clears its bars, its choices stay
        return
      end
    end
  end
  local panel = newObject("ScrollBox", {
    GetChildrenCount = function() return #s.children end,
    GetChildAt = function(self, i) local r = s.children[i + 1]; return r and r.obj end,
    AddChild = function(self, obj)
      local r = s.byObj[obj]
      if rawget(obj, "_p").Slot ~= nil then error("AddChild: the widget already has a parent") end
      s.children[#s.children + 1] = r
      if r.button ~= nil then r.button = "None" end   -- the row's start-up runs again: its button shows its default text
      return slotOf(r)
    end,
  })
  -- a game row is lit (look true) or greyed by AnmEvent_SetEnableBuutton, which does nothing when NowEnabled already says so;
  -- opts.greyed = { [i] = true } greys the game's row i, the others are lit
  local function gameRow(r, i)
    r.padding, r.horizontal, r.vertical = { Left = i, Top = i + 1, Right = i + 2, Bottom = i + 3 }, i % 4, (i + 1) % 4
    local p = rawget(r.obj, "_p")
    p.NowEnabled = not (opts.greyed or {})[i]
    r.look = p.NowEnabled
    -- opts.selector = { [i] = { choices, current } } gives the game's row i a left/right selector; opts.button = { [i] = text }
    -- gives it a button showing that text (the Seed row)
    local sel = (opts.selector or {})[i]
    if sel then
      local lr = { choices = sel[1], current = sel[2], bars = #sel[1] }
      r.lr = lr
      local arr = setmetatable({}, { __index = function(_, k)
        if k == "GetArrayNum" then return function() return #lr.choices end end
        local v = lr.choices[k]
        return v and { ToString = function() return v end } or nil
      end })
      p.WBP_OptionSettings_ListContentLR = newObject("WBP_OptionSettings_ListContentLR_C", {
        Selections = arr,
        SetupSelections = function(self, list, current)
          if type(list) ~= "table" or math.type(current) ~= "integer" then error("SetupSelections needs a list and an index") end
          lr.choices, lr.current, lr.bars = list, current, #list
        end,
      })
      rawget(p.WBP_OptionSettings_ListContentLR, "_p").Current = sel[2]
    end
    local btn = (opts.button or {})[i]
    if btn ~= nil then
      r.button = btn
      p.WBP_Title_WorldSettings_ListButton = newObject("WBP_Title_WorldSettings_ListButton_C", {
        Text_Main = newObject("TextBlock", {
          GetText = function() return { ToString = function() return r.button end } end,
          SetText = function(self, ft) if type(ft) ~= "table" or ft._ft == nil then error("SetText needs an FText") end; r.button = ft._ft end,
        }),
      })
    end
    p.AnmEvent_SetEnableBuutton = function(self, on)
      if type(on) ~= "boolean" then error("AnmEvent_SetEnableBuutton needs a boolean") end
      if on == p.NowEnabled then return end
      p.NowEnabled = on; r.look = on
    end
    s.children[#s.children + 1] = r
    slotOf(r)
  end
  s.sliderLike, s.switchLike = newRow(M.OPTION_SLIDER), newRow(M.OPTION_SWITCH)
  local raidAt = opts.raidAt == nil and 2 or opts.raidAt
  s.own = {}
  for i = 1, opts.own or 4 do
    s.own[i] = newRow(i % 2 == 1 and M.OPTION_SLIDER or M.OPTION_SWITCH)
    gameRow(s.own[i], i)
    if raidAt == i then
      gameRow(s.switchLike, 10)
      if opts.caution then
        s.caution = { padding = {} }
        s.caution.obj = named("Overlay_C", { RemoveFromParent = function(self) s.unparent(self) end })
        local name = "Overlay /Engine/Transient.GameEngine_0:Screen.Overlay_Caution_EnableRaid"
        rawget(s.caution.obj, "_p").GetFullName = function() return name end
        s.byObj[s.caution.obj] = s.caution
        gameRow(s.caution, 20)
      end
    end
  end
  s.player = newObject("PalPlayerController", {})
  local props = { GetOwningPlayer = function() return s.player end, IsEditedSettingFlag = false, IsEditedInCustomSetting = false }
  if not opts.notReady then
    props.ScrollBox_DifficultySetting, props.WorldSettings_BaseCampWorkerNum, props.WorldSettings_EnableRaid = panel, s.sliderLike.obj, s.switchLike.obj
  end
  s.menu, s.menuName = named("WBP_Title_WorldSettings_C", props)
  s.outer = newObject("WBP_WorldSetting_C", { WBP_Title_WorldSettings = s.menu })
  function s.ready()   -- the game's own rows arrive a few frames late
    local p = rawget(s.menu, "_p")
    p.ScrollBox_DifficultySetting, p.WorldSettings_BaseCampWorkerNum, p.WorldSettings_EnableRaid = panel, s.sliderLike.obj, s.switchLike.obj
  end
  function s.load()
    for _, path in ipairs(M.SCREEN_PATHS) do w.addFunction(path, (opts.native or {})[path] and 0x820400 or 0x820000) end
    w.paths[M.ROW_CLASS] = newObject("WidgetBlueprintGeneratedClass", {})
    w.paths["/Script/UMG.Default__WidgetBlueprintLibrary"] = newObject("WidgetBlueprintLibrary", {
      Create = function(self, owner, class, player)
        if owner ~= s.menu or class ~= w.paths[M.ROW_CLASS] or player ~= s.player then error("Create: wrong owner, class or player") end
        local r = newRow(nil)
        s.made[r.obj] = r
        s.created = s.created + 1
        return r.obj
      end,
    })
    for _, fn in ipairs(M.notifies) do fn(s.outer) end
  end
  function s.open(directory, isNew)
    local res = h.fire(M.SETUP_PATH, s.menu, {}, isNew == true, true, directory, "A world")
    M.runOnce(0)
    return res
  end
  -- the mod's rows, in list order
  function s.rows()
    local out = {}
    for _, r in ipairs(s.children) do if s.made[r.obj] then out[#out + 1] = r end end
    return out
  end
  function s.row(i) return s.rows()[i] end
  function s.move(i, value)
    local r = s.row(i)
    local res
    if type(value) == "boolean" then res = h.fire(M.SWITCH_EVENT, r.obj, value)
    else
      r.value.text = tostring(value)   -- the game's slider wrote its bare number before telling the row
      res = h.fire(M.SLIDER_EVENT, r.obj, value)
    end
    return res
  end
  function s.save(ok) return h.fire(M.SAVED_PATH, s.outer, ok) end
  function s.start() return h.fire(M.NEWGAME_PATH, s.outer, {}) end
  function s.edited() local p = rawget(s.menu, "_p"); return p.IsEditedSettingFlag == true and p.IsEditedInCustomSetting == true end
  return s
end

return M
