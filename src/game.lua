-- Reprisal: every touch of the game, in one file. Loaded as `return function(X) ... end`.
-- A game object is looked up again each time and checked with IsValid before use; nothing here keeps one
-- between two callbacks. The calls come from the probe that ran on the real server on 2026-11-28 unless a
-- comment says "supposed": those were read in the class map and never run.
return function(X)
  local R = X.rules
  local G = {}

  G.PATHS = {
    invader = "/Game/Pal/DataTable/Invader/DT_PalInvader.DT_PalInvader",
    drop = "/Game/Pal/DataTable/Character/DT_PalDropItem.DT_PalDropItem",
    utility = "/Script/Pal.Default__PalUtility",
  }
  G.MONSTER_TABLES = {
    "/Game/Pal/DataTable/Character/DT_PalMonsterParameter.DT_PalMonsterParameter",
    "/Game/Pal/DataTable/Character/DT_PalMonsterParameter_Common.DT_PalMonsterParameter_Common",
  }
  G.ITEM_TABLES = {
    "/Game/Pal/DataTable/Item/DT_ItemDataTable.DT_ItemDataTable",
    "/Game/Pal/DataTable/Item/DT_ItemDataTable_Common.DT_ItemDataTable_Common",
  }
  local MAX_SLOTS = 256
  local MAX_MEMBERS = 64

  -- ---------------------------------------------------------------- small safe helpers

  function G.valid(o)
    if o == nil then return false end
    local ok, v = pcall(function() return o:IsValid() end)
    return ok and v == true
  end

  function G.isCDO(o)
    local ok, v = pcall(function() return o:HasAnyFlags(0x30) end)
    return ok and v == true
  end

  function G.str(v)
    local t = type(v)
    if t == "number" or t == "boolean" or t == "string" or t == "nil" then return X.text.fmt(v) end
    local ok, s = pcall(function() return v:ToString() end)
    if ok and type(s) == "string" then return s end
    return "<" .. t .. ">"
  end

  -- The loader answers a name that is not a member of an object with an invalid placeholder.
  function G.missing(v)
    local t = type(v)
    if t ~= "userdata" and t ~= "table" then return false end
    local ok, r = pcall(function() return v:IsValidField() end)
    return ok and r == false
  end

  function G.isNull(v)
    local t = type(v)
    if t ~= "userdata" and t ~= "table" then return false end
    local ok, r = pcall(function() return v:IsValid() end)
    return ok and r == false
  end

  function G.read(o, field)
    return pcall(function() return o[field] end)
  end

  -- number or nil
  function G.readNum(o, field)
    local ok, v = G.read(o, field)
    if ok and type(v) == "number" then return v end
    return nil
  end

  function G.readStr(o, field)
    local ok, v = G.read(o, field)
    if not ok or v == nil then return "?" end
    if G.missing(v) then return "?" end
    if G.isNull(v) then return "?" end
    return G.str(v)
  end

  -- An object-valued field: the object when it is valid, else nil.
  function G.readObj(o, field)
    local ok, v = G.read(o, field)
    if ok and G.valid(v) then return v end
    return nil
  end

  function G.call(o, name, ...)
    local args = table.pack(...)
    return pcall(function()
      local fn = o[name]
      return fn(o, table.unpack(args, 1, args.n))
    end)
  end

  function G.className(o)
    local ok, s = pcall(function() return o:GetClass():GetFName():ToString() end)
    return ok and s or "?"
  end

  -- The address is only a key to look a raid up again; it is never logged.
  function G.address(o)
    local ok, a = pcall(function() return o:GetAddress() end)
    if ok and a ~= nil then return tostring(a) end
    return nil
  end

  -- The key of one raid: the incident's address plus its own object name (`inc:GetFName():ToString()`; the engine
  -- numbers each new object), so a new incident that lands on the address of an old one is another raid. Never
  -- logged. Returns the key and whether the name part could be read ("?" stands in when it could not).
  function G.incidentKey(o)
    local addr = G.address(o)
    if not addr then return nil end
    local ok, name = pcall(function() return o:GetFName():ToString() end)
    if ok and type(name) == "string" and name ~= "" then return addr .. "|" .. name, true end
    return addr .. "|?", false
  end

  function G.find(path)
    local ok, o = pcall(StaticFindObject, path)
    if ok and G.valid(o) then return o end
    return nil
  end

  -- The running world's save folder name (32 hexadecimal characters) as the game instance gives it, or nil. The game
  -- instance lives as long as the process; it is looked up each time all the same, like every other object here.
  function G.worldId()
    local ok, gi = pcall(FindFirstOf, "PalGameInstance")
    if not ok or not G.valid(gi) then return nil end
    local okc, v = G.call(gi, "GetSelectedWorldSaveDirectoryName")
    if not okc or v == nil then return nil end
    local s = type(v) == "string" and v or G.str(v)
    if type(s) ~= "string" or s == "" then return nil end
    return s
  end

  function G.live(className)
    local out = {}
    local ok, list = pcall(FindAllOf, className)
    if not ok then
      X.log("FindAllOf " .. className .. " raised: " .. tostring(list))
      return out
    end
    for _, o in ipairs(list or {}) do
      if G.valid(o) and not G.isCDO(o) then out[#out + 1] = o end
    end
    return out
  end

  function G.guidOf(t)
    if t == nil then return nil end
    local ok, g = pcall(function() return { A = t.A, B = t.B, C = t.C, D = t.D } end)
    if not ok then return nil end
    for _, k in ipairs({ "A", "B", "C", "D" }) do
      if type(g[k]) ~= "number" then return nil end
    end
    return g
  end

  function G.guidKey(g) return string.format("%d:%d:%d:%d", g.A, g.B, g.C, g.D) end

  function G.guidLess(a, b)
    for _, k in ipairs({ "A", "B", "C", "D" }) do
      if a[k] ~= b[k] then return a[k] < b[k] end
    end
    return false
  end

  function G.vec(v)
    if v == nil then return nil end
    local ok, x, y, z = pcall(function() return v.X, v.Y, v.Z end)
    if ok and type(x) == "number" and type(y) == "number" and type(z) == "number" then return { x = x, y = y, z = z } end
    return nil
  end

  -- Run fn once after ms (an integer) on the game thread. The callback returns nothing and never throws.
  function G.later(ms, fn)
    local wrapped = function()
      local ok, err = pcall(fn)
      if not ok then pcall(X.log, "timer callback error: " .. tostring(err)) end
    end
    local ok, err = pcall(ExecuteInGameThreadWithDelay, math.tointeger(ms) or 1000, wrapped)
    if not ok then pcall(X.log, "timer registration failed: " .. tostring(err)) end
    return ok
  end

  -- ---------------------------------------------------------------- tables (read only)

  local KINDS = { "A", "B", "C", "D", "E" }   -- the five kinds of member of a raid row

  local function findRow(dt, name)
    local ok, r = pcall(function() return dt:FindRow(name) end)
    if ok then return r end
    return nil
  end

  -- The raid table as a list of { group, wave, kinds }. Row names come from ForEachRow (the callback returns nothing),
  -- the fields from FindRow, which is how the probe read them. Falls back to the row names "1".."400". `kinds` holds the five
  -- kinds of member of the row, A to E, as plain values: { id (CharactorID_<k>, sic), otomo, number, level (LevelMin_<k>) }.
  -- Read once at start-up, never inside a hook frame.
  function G.waveRows()
    local dt = G.find(G.PATHS.invader)
    if not dt then return nil, "DT_PalInvader not found" end
    local names = {}
    pcall(function() dt:ForEachRow(function(name, row) names[#names + 1] = G.str(name) end) end)
    local how = "ForEachRow"
    if #names == 0 then
      how = "row names 1..400"
      for i = 1, 400 do names[#names + 1] = tostring(i) end
    end
    local rows = {}
    for _, name in ipairs(names) do
      local row = findRow(dt, name)
      if row ~= nil then
        local group, wave = G.readStr(row, "GroupName"), G.readNum(row, "Wave")
        if group ~= "?" and wave then
          local kinds = {}
          for _, k in ipairs(KINDS) do
            kinds[#kinds + 1] = { id = G.readStr(row, "CharactorID_" .. k), otomo = G.readStr(row, "Otomo_" .. k),
              number = G.readNum(row, "Number_" .. k), level = G.readNum(row, "LevelMin_" .. k) }
          end
          rows[#rows + 1] = { name = name, group = group, wave = wave, kinds = kinds }
        end
      end
    end
    if #rows == 0 then return nil, "no readable row in DT_PalInvader (" .. how .. ")" end
    return rows, how
  end

  -- The game's map drop of the alphas (DT_PalDropItem, read in the 1.0.5 dump: CharacterID, Level, then ItemId1..10, Rate1..10 in
  -- percent, min1..10 and Max1..10, sic; an empty slot reads None). An alpha's row gives its Ancient Civilization Parts and its
  -- Precious item; its species parts sit there at rate 0. Only rows whose name starts with BOSS_ (any case: alphas.lua has a
  -- Boss_Anubis) are read, and only those of `wanted` (lower-case id -> the alpha's own id) are kept, under the alpha's own id:
  -- a list of { id, level, lines = { {item, rate, min, max} } }, lines of rate 0 left out.
  -- Read once at start-up, never inside a hook frame.
  function G.dropRows(wanted)
    local dt = G.find(G.PATHS.drop)
    if not dt then return nil, "DT_PalDropItem not found" end
    local names = {}
    pcall(function() dt:ForEachRow(function(name, row) names[#names + 1] = G.str(name) end) end)
    if #names == 0 then return nil, "DT_PalDropItem lists no row (ForEachRow)" end
    local out = {}
    for _, name in ipairs(names) do
      if type(name) == "string" and name:sub(1, 5):upper() == "BOSS_" then
        local row = findRow(dt, name)
        local id = wanted[(row ~= nil and G.readStr(row, "CharacterID") or "?"):lower()]
        if id then
          local lines = {}
          for i = 1, 10 do
            local item, rate = G.readStr(row, "ItemId" .. i), G.readNum(row, "Rate" .. i)
            local mn, mx = G.readNum(row, "min" .. i), G.readNum(row, "Max" .. i)
            if item ~= "?" and item ~= "None" and rate and rate > 0 and mn and mx then
              lines[#lines + 1] = { item = item, rate = rate, min = mn, max = mx }
            end
          end
          out[#out + 1] = { id = id, level = G.readNum(row, "Level") or 0, lines = lines }
        end
      end
    end
    return out, #names .. " rows listed"
  end

  -- Group name of one raid row, or nil + reason. (The probe read row=139 this way.)
  function G.rowGroup(rowName)
    if type(rowName) ~= "string" or rowName == "" or rowName == "?" or rowName == "None" then return nil, "no row name" end
    local dt = G.find(G.PATHS.invader)
    if not dt then return nil, "DT_PalInvader not found" end
    local row = findRow(dt, rowName)
    if row == nil then return nil, "row not in DT_PalInvader" end
    local group = G.readStr(row, "GroupName")
    if group == "?" then return nil, "row has no readable GroupName" end
    return group
  end

  -- true / false / nil (no table could be read)
  local function rowExists(paths, id)
    local any
    for _, path in ipairs(paths) do
      local dt = G.find(path)
      if dt then
        any = true
        if findRow(dt, id) ~= nil then return true end
      end
    end
    if any then return false end
    return nil
  end
  function G.monsterExists(id) return rowExists(G.MONSTER_TABLES, id) end
  function G.itemExists(id) return rowExists(G.ITEM_TABLES, id) end

  -- ---------------------------------------------------------------- manager, bases, incidents

  function G.manager()
    local list = G.live("BP_PalInvaderManager_C")
    if #list == 0 then list = G.live("PalInvaderManager") end
    return list[1]
  end

  function G.basePos(model)
    local ok, t = G.call(model, "GetTransform")
    if ok and t ~= nil then
      local okt, tr = pcall(function() return t.Translation end)
      local p = okt and G.vec(tr) or nil
      if p then return p end
    end
    local okf, tf = G.read(model, "Transform")
    if okf and tf ~= nil then
      local okt, tr = pcall(function() return tf.Translation end)
      return okt and G.vec(tr) or nil
    end
    return nil
  end

  -- Live bases sorted by id, so an index stays the same while the set of bases does. The id is never logged.
  function G.bases()
    local list = {}
    for _, m in ipairs(G.live("PalBaseCampModel")) do
      local ok, idv = G.call(m, "GetId")
      local gid = ok and G.guidOf(idv) or nil
      if not gid then
        local okf, f = G.read(m, "ID")
        gid = okf and G.guidOf(f) or nil
      end
      local entry = { model = m, gid = gid, pos = G.basePos(m) }
      local okl, lv = G.call(m, "GetLevel")
      if okl and type(lv) == "number" then entry.level = lv else entry.level = G.readNum(m, "Level_InGuildProperty") end
      list[#list + 1] = entry
    end
    table.sort(list, function(a, b)
      if a.gid and b.gid then return G.guidLess(a.gid, b.gid) end
      return a.gid ~= nil and b.gid == nil
    end)
    for i, e in ipairs(list) do e.index = i end
    return list
  end

  function G.baseByGuid(bases, gid)
    if not gid then return nil end
    for _, e in ipairs(bases) do
      if e.gid and G.guidKey(e.gid) == G.guidKey(gid) then return e end
    end
    return nil
  end

  function G.incidents()
    local list = G.live("PalInvaderIncidentBase")
    if #list == 0 then list = G.live("BP_PalIncidentInvaderEnemy_C") end
    return list
  end

  -- A live incident found again by its key (a game object is never kept between two callbacks), or nil.
  function G.incidentByKey(key)
    for _, o in ipairs(G.incidents()) do
      if G.incidentKey(o) == key then return o end
    end
    return nil
  end

  -- Length of the incident's IndividualHandleList, or nil when it cannot be read. The real log shows 0 at the first
  -- wave of a raid and a positive number at every later wave.
  function G.handleCount(inc)
    local ok, arr = pcall(function() return inc.IndividualHandleList end)
    if not ok or arr == nil or G.missing(arr) then return nil end
    local okn, n = pcall(function() return #arr end)
    if okn and type(n) == "number" then return n end
    return nil
  end

  function G.isInvaderIncident(o)
    if not G.valid(o) then return false end
    local ok, v = pcall(function() return o:IsA("/Script/Pal.PalInvaderIncidentBase") end)
    return ok and v == true
  end

  -- The base entry a raid targets (looked up in `bases`), or nil.
  function G.targetBase(inc, bases)
    local ok, model = G.call(inc, "GetTargetCampModel")
    if ok and G.valid(model) then
      local okg, idv = G.call(model, "GetId")
      local e = okg and G.baseByGuid(bases, G.guidOf(idv)) or nil
      if e then return e end
    end
    local dp = G.readObj(inc, "DynamicParameter")
    if dp then
      local okt, t = G.read(dp, "TargetBaseCampID")
      if okt then return G.baseByGuid(bases, G.guidOf(t)) end
    end
    return nil
  end

  -- ---------------------------------------------------------------- the member array

  -- Count of InvaderMember, or nil + reason. An index above this count is never read: it would grow the array.
  function G.memberCount(inc)
    local ok, arr = pcall(function() return inc.InvaderMember end)
    if not ok or arr == nil then return nil, "InvaderMember unreadable" end
    local okn, n = pcall(function() return #arr end)
    if not okn or type(n) ~= "number" then return nil, "InvaderMember length unreadable" end
    return math.min(n, MAX_MEMBERS)
  end

  local function member(inc, i)
    local ok, arr = pcall(function() return inc.InvaderMember end)
    if not ok or arr == nil then return nil end
    local okn, n = pcall(function() return #arr end)
    if not okn or type(n) ~= "number" or i < 1 or i > n then return nil end
    local m
    if not pcall(function() m = arr[i] end) then return nil end
    return m
  end

  function G.memberInfo(inc, i)
    local m = member(inc, i)
    if m == nil then return nil end
    return { id = G.readStr(m, "CharacterID"), level = G.readNum(m, "Level"), otomo = G.readStr(m, "Otomo") }
  end

  -- Rewrite one member in place: CharacterID, Level, Otomo "no". Returns ok, text (what each write did).
  function G.rewriteMember(inc, i, id, level)
    local m = member(inc, i)
    if m == nil then return false, "member " .. i .. " not readable" end
    local w1, e1 = pcall(function() m.CharacterID = FName(id) end)
    local w2, e2 = pcall(function() m.Level = level end)
    local w3, e3 = pcall(function() m.Otomo = FName("no") end)
    return w1 and w2 and w3, string.format("CharacterID=%s Level=%s Otomo=%s", w1 and "ok" or tostring(e1), w2 and "ok" or tostring(e2), w3 and "ok" or tostring(e3))
  end

  -- Turn one member into another kind of raider: CharacterID and Otomo only (the Level stays as the game set it). Each write is
  -- its own pcall. Returns true when both went through.
  function G.setMemberKind(inc, i, id, otomo)
    local m = member(inc, i)
    if m == nil then return false end
    local w1 = pcall(function() m.CharacterID = FName(id) end)
    local w2 = pcall(function() m.Otomo = FName(otomo or "no") end)
    return w1 and w2
  end

  -- Where an actor stands, as a plain vector; nil when it is gone or unreadable.
  function G.actorPos(actor)
    if not G.valid(actor) then return nil end
    local ok, loc = G.call(actor, "K2_GetActorLocation")
    return ok and G.vec(loc) or nil
  end

  -- The raid's chosen row (its title on each player's banner, sent once after wave 1 has spawned). True when the write went
  -- through and reads back.
  function G.setChosenRow(inc, rowName)
    if not pcall(function() inc.ChosenInvaderDataRowName = FName(rowName) end) then return false end
    return G.readStr(inc, "ChosenInvaderDataRowName") == rowName
  end

  function G.setMemberLevel(inc, i, level)
    local m = member(inc, i)
    if m == nil then return false end
    return (pcall(function() m.Level = level end))
  end

  -- ---------------------------------------------------------------- players

  local function charLevel(ch)
    local comp = G.readObj(ch, "CharacterParameterComponent")
    if not comp then return nil end
    local ok, v = G.call(comp, "GetLevel")
    if ok and type(v) == "number" then return v end
    local lv
    pcall(function() lv = comp.IndividualParameter.SaveParameter.Level end)
    if type(lv) == "number" then return lv end
    return nil
  end

  -- ---------------------------------------------------------------- who is really connected

  -- A player who is not really connected counts for nothing. The server may keep the old objects of a client that dropped (a
  -- crashed game's old character may stay in the world, and its state may outlive its controller), so FindAllOf("PalPlayerState")
  -- and FindAllOf("PalPlayerCharacter") can hold an entry of a player who is gone. What tells them apart (class map, 1.0.5):
  --   * PalPlayerController: one per client the server really holds (the game's own player list; a public server-only mod lists its
  --     online players the same way). Its PlayerState (Controller.PlayerState) is the live state. A state that no controller holds is
  --     a stale one. Used only when EVERY controller's PlayerState could be read, so a half-read list never drops a real player.
  --     A character whose own Controller is one of these controllers is a live player: the controller vouches for him and his state
  --     is the controller's PlayerState, whatever his CachedPlayerState says (round 4 review).
  --   * PlayerState.bIsInactive: the engine's flag for the copy of a dropped player's state. NOT relied on: that list is AGameMode's,
  --     and Palworld's game mode is PalGameModeBase : GameModeBase (usmap 1.0.5), which probably keeps no inactive copies. Still
  --     read, harmless when it never fires.
  --   * PalPlayerCharacter.bIsLogoutPlayer and a controller of class PalLogoutPlayerController: the character of a logged-out player.
  --     bIsLogoutPlayer is on PalPlayerCharacter and NOT on PalPlayerState in the class map (the old state filter read a field that
  --     class does not have, so it never filtered anything); it is still read on a state, harmless when the field is absent.
  --   * A character with no readable state and no live controller (the likely shape of an old body: state destroyed, controller gone)
  --     is stale, but only when the controller list is usable: a real player has both.
  -- Two characters that carry one state are one player (the old body re-linked to the new state): one entry per state address.
  -- A state or character none of this can judge counts as live (the old behaviour) and the log says once that it could not be told.
  -- The log says counts and reasons, never a name, an id or an address.

  -- The addresses of the states the game's PalPlayerControllers hold, and the controllers themselves (byController: address -> its state,
  -- or false). Returns ctx = { usable, owned, byController, controllers, why }.
  function G.liveContext()
    local ctx = { usable = false, owned = {}, controllers = 0, byController = {} }
    local list = G.live("PalPlayerController")
    ctx.controllers = #list
    if #list == 0 then ctx.why = "no PalPlayerController was found"; return ctx end
    local unread = 0
    for _, c in ipairs(list) do
      local st = G.readObj(c, "PlayerState")
      local a = st and G.address(st) or nil
      if a then ctx.owned[a] = true else unread = unread + 1 end
      local ca = G.address(c)
      if ca then ctx.byController[ca] = st or false end   -- false: the controller is live, its state could not be read
    end
    if unread > 0 then ctx.why = unread .. " of " .. #list .. " PalPlayerController(s) had no readable PlayerState"; return ctx end
    ctx.usable = true   -- every controller gave its state: a state outside this set is held by none of them
    return ctx
  end

  -- "live", "stale" (+ the reason) or "unknown" for one PalPlayerState.
  function G.stateStatus(ctx, st)
    if st == nil or not G.valid(st) then return "stale", "invalid state" end
    local oki, inactive = G.read(st, "bIsInactive")
    if oki and inactive == true then return "stale", "inactive state" end
    local okl, logout = G.read(st, "bIsLogoutPlayer")
    if okl and logout == true then return "stale", "logged-out state" end
    if ctx.usable then
      local a = G.address(st)
      if a then
        if ctx.owned[a] then return "live" end
        return "stale", "no controller holds it"
      end
    end
    return "unknown"
  end

  -- One log line per change: how many stale entries a pass ignored and why, and when the game's own list could not be read.
  local lastLiveNote = {}
  local function noteLive(where, stale, unknown, ctx)
    local reasons = {}
    for why, n in pairs(stale) do reasons[#reasons + 1] = n .. " " .. why end
    table.sort(reasons)
    local parts = {}
    if #reasons > 0 then parts[#parts + 1] = "stale " .. where .. " ignored (not really connected): " .. table.concat(reasons, ", ") end
    if unknown > 0 then
      parts[#parts + 1] = unknown .. " " .. where .. " could not be told live from stale (" .. tostring(ctx.why or "no sign was readable") .. "): counted as live"
    end
    local text = table.concat(parts, " | ")
    if text ~= (lastLiveNote[where] or "") and text ~= "" then X.log(text) end
    lastLiveNote[where] = text
  end

  local function addStale(stale, why) stale[why] = (stale[why] or 0) + 1 end

  -- Connected players: list of { level, pos, state }, and an info table. `state` is the player's PalPlayerState
  -- (its InventoryData takes the loot); it is only good inside the callback that asked.
  -- Level, position and the state come from the PalPlayerCharacter (GetLevel and K2_GetActorLocation: the probe's
  -- calls); the character's CachedPlayerState (supposed, class map) pairs it with the inventory. When no
  -- character gives a state, the states themselves are listed with their CachedPlayerLocation (supposed) and NO
  -- level: the two FindAllOf lists come in no promised order, so a level is never paired with a state by index.
  -- A character of a player who is not really connected (see above) is left out, and so is a state that is stale.
  function G.players()
    local out, withState, fromStates = {}, 0, false
    local ctx = G.liveContext()
    local stale, unknown = {}, 0
    for _, ch in ipairs(G.live("PalPlayerCharacter")) do
      local why
      local okl, logout = G.read(ch, "bIsLogoutPlayer")
      if okl and logout == true then why = "logged-out character" end
      local ctl = G.readObj(ch, "Controller")
      if not why then
        if ctl and G.className(ctl):find("LogoutPlayerController", 1, true) then why = "character held by a logout controller" end
      end
      -- a live PalPlayerController holds him: he is connected, and his state is the controller's
      local vouched, state = false, nil
      if not why and ctl then
        local ca = G.address(ctl)
        local held = ca and ctx.byController[ca]
        if held ~= nil then vouched = true; state = held or nil end
      end
      state = state or G.readObj(ch, "CachedPlayerState") or G.readObj(ch, "PlayerState")
      if not why and not vouched then
        if state then
          local status, swhy = G.stateStatus(ctx, state)
          if status == "stale" then why = "character whose state is stale (" .. swhy .. ")"
          elseif status == "unknown" then unknown = unknown + 1 end
        elseif ctx.usable then
          why = "character with no readable state and no live controller"
        else
          unknown = unknown + 1
        end
      end
      if why then
        addStale(stale, why)
      else
        local e = { level = charLevel(ch), vouched = vouched }
        local ok, loc = G.call(ch, "K2_GetActorLocation")
        if ok then e.pos = G.vec(loc) end
        e.state = state
        out[#out + 1] = e
      end
    end
    -- one entry per state address: two characters carrying one state are one player (the one a live controller holds is kept)
    local kept, at, dups = {}, {}, 0
    for _, e in ipairs(out) do
      local a = e.state and G.address(e.state) or nil
      local k = a and at[a]
      if k then
        dups = dups + 1
        if e.vouched and not kept[k].vouched then kept[k] = e end
      else
        kept[#kept + 1] = e
        if a then at[a] = #kept end
      end
    end
    out = kept
    for _, e in ipairs(out) do if e.state then withState = withState + 1 end end
    local dupText = dups > 0 and (dups .. " player character(s) shared a state with another character: counted once") or ""
    if dupText ~= (lastLiveNote["duplicate characters"] or "") and dupText ~= "" then X.log(dupText) end
    lastLiveNote["duplicate characters"] = dupText
    noteLive("player character(s)", stale, unknown, ctx)
    if withState == 0 then
      local byState, sstale, sunknown = {}, {}, 0
      for _, st in ipairs(G.live("PalPlayerState")) do
        local status, swhy = G.stateStatus(ctx, st)
        if status == "stale" then
          addStale(sstale, swhy)
        else
          if status == "unknown" then sunknown = sunknown + 1 end
          local okp, p = G.read(st, "CachedPlayerLocation")
          byState[#byState + 1] = { state = st, pos = okp and G.vec(p) or nil }
        end
      end
      noteLive("player state(s)", sstale, sunknown, ctx)
      if #byState > 0 then
        -- the inventories and positions come from the states; e.level stays nil
        out = byState
        withState, fromStates = #out, true
      end
    end
    return out, { count = #out, withState = withState, fromStates = fromStates }
  end

  -- Every connected player's PalPlayerState, as { state } entries, whether or not he has a live character (a clan member
  -- dead on the respawn screen is still connected). The beaten-boss gate needs no position and no level, so it reads this
  -- list and not G.players(). A state that is stale (see above: a dropped player's old state) is left out. Returns the list.
  function G.connected()
    local out = {}
    local ctx = G.liveContext()
    local stale, unknown = {}, 0
    for _, st in ipairs(G.live("PalPlayerState")) do
      local status, why = G.stateStatus(ctx, st)
      if status == "stale" then
        addStale(stale, why)
      else
        if status == "unknown" then unknown = unknown + 1 end
        out[#out + 1] = { state = st }
      end
    end
    noteLive("player state(s)", stale, unknown, ctx)
    return out
  end

  -- The connected players within radius of a position, and how many players were looked at.
  -- Players within `radius` of `pos`, or of `pos2` when given (the place a boss died). Each player once.
  function G.playersNear(pos, radius, pos2)
    local all, info = G.players()
    local near = {}
    for _, e in ipairs(all) do
      if R.within(e.pos, pos, radius) or (pos2 ~= nil and R.within(e.pos, pos2, radius)) then near[#near + 1] = e end
    end
    return near, all, info
  end

  -- ---------------------------------------------------------------- the clan and the tower flags (supposed paths)

  local function zeroGuid(g) return g.A == 0 and g.B == 0 and g.C == 0 and g.D == 0 end

  -- The clan (guild) of a base: PalBaseCampModel.GroupIdBelongTo (class map, never run). Returns the guid or nil + reason.
  function G.baseGroup(model)
    local ok, v = G.read(model, "GroupIdBelongTo")
    if not ok or v == nil or G.missing(v) then return nil, "step 1 failed: PalBaseCampModel.GroupIdBelongTo is not readable" end
    local g = G.guidOf(v)
    if not g then return nil, "step 1 failed: PalBaseCampModel.GroupIdBelongTo holds no guid" end
    if zeroGuid(g) then return nil, "step 1 failed: PalBaseCampModel.GroupIdBelongTo is the empty guid (the base has no clan)" end
    return g
  end

  -- Is this connected player in the clan `group`? PalPlayerState.GuildBelongTo (a PalGroupGuildBase) -> ID, compared with the
  -- base's group id (class map, never run). Returns "member", "other", or nil + reason (a failing step, named).
  function G.playerClan(state, group)
    if state == nil then return nil, "step 2 failed: the player has no PalPlayerState" end
    local gb = G.readObj(state, "GuildBelongTo")
    if not gb then return nil, "step 2 failed: PalPlayerState.GuildBelongTo is not readable" end
    local ok, idv = G.read(gb, "ID")
    local g = ok and idv ~= nil and not G.missing(idv) and G.guidOf(idv) or nil
    if not g or zeroGuid(g) then return nil, "step 3 failed: GuildBelongTo.ID is not readable" end
    if G.guidKey(g) == G.guidKey(group) then return "member" end
    return "other"
  end

  G.CLAN_PATH = "PalPlayerState.GuildBelongTo.ID against PalBaseCampModel.GroupIdBelongTo"
  G.FLAG_PATH = "PalPlayerState.RecordData.TowerBossDefeatFlag.Items[i].Key/Value"

  -- One player's defeat flag as a list of { key, value } (key text, value boolean), or nil + reason (a failing step, named).
  -- PalPlayerState.RecordData -> PalPlayerRecordData.<field> -> Items (class map: an array of { Key (name), Value (bool) }).
  -- field: "TowerBossDefeatFlag" (the towers) or "NormalBossDefeatFlag" (the field alphas, by its name in the usmap; its keys
  -- are not known yet). How a boss is keyed is NOT known: the keys are returned as the game gives them.
  function G.defeatFlags(state, field)
    if state == nil then return nil, "step 1 failed: the player has no PalPlayerState" end
    local rec = G.readObj(state, "RecordData")
    if not rec then return nil, "step 1 failed: PalPlayerState.RecordData is not readable" end
    local okf, flag = G.read(rec, field)
    if not okf or flag == nil or G.missing(flag) then return nil, "step 2 failed: PalPlayerRecordData." .. field .. " is not readable" end
    local oki, arr = G.read(flag, "Items")
    if not oki or arr == nil or G.missing(arr) then return nil, "step 3 failed: " .. field .. ".Items is not readable" end
    local okn, n = pcall(function() return #arr end)
    if not okn or type(n) ~= "number" then return nil, "step 3 failed: " .. field .. ".Items has no readable length" end
    local list, bad = {}, 0
    for i = 1, math.min(n, MAX_SLOTS) do
      local item
      local okItem = pcall(function() item = arr[i] end)
      local key = okItem and item ~= nil and G.readStr(item, "Key") or "?"
      local okv, v = false, nil
      if key ~= "?" then okv, v = G.read(item, "Value") end
      if key ~= "?" and okv and type(v) == "boolean" then
        list[#list + 1] = { key = key, value = v }
      else
        bad = bad + 1
      end
    end
    if n > 0 and #list == 0 then return nil, "step 4 failed: no entry of " .. field .. ".Items has a readable Key and Value" end
    return list, { items = n, unreadable = bad }
  end

  function G.towerFlags(state) return G.defeatFlags(state, "TowerBossDefeatFlag") end

  -- How many of an item the inventory holds (CountItemNum, read by the probe on the server: 139 -> 140), or nil.
  local function countOf(inv, item)
    local ok, n = G.call(inv, "CountItemNum", FName(item))
    if ok and type(n) == "number" then return n end
    return nil
  end

  -- Item grant that worked on the real server: returns the game's result code (0 = success) or nil + reason, then the item's
  -- count in the inventory before and after (nil when it cannot be read). A success code alone did not prove the items arrived
  -- (PK, 2026-12-10: a boss raid logged "0 failed" for 210 Dog Coins that he never saw).
  function G.grant(state, item, count)
    local inv = G.readObj(state, "InventoryData")
    if not inv then return nil, "no inventory object" end
    local before = countOf(inv, item)
    local ok, res = G.call(inv, "AddItem_ServerInternal", FName(item), count, false, 0.0, true)
    if not ok then return nil, tostring(res) end
    if type(res) ~= "number" then return nil, "no result code (" .. G.str(res) .. ")" end
    return res, nil, before, countOf(inv, item)
  end

  -- One card of the game's item log on that player's screen: PalPlayerState.AddItemGetLog_ToClient(FPalStaticItemIdAndNum
  -- ItemAndNum, float DelayTime), a Client Reliable function (BaseLedger's reference header PalPlayerState.h; its name is in
  -- the 1.0.5 exe; the struct's fields StaticItemId (Name) and Num (Int) read in the loader's usmap). The grant's own
  -- bNotifyLog showed the player nothing on the dedicated server (PK, 2026-12-10: only the game's raid reward had cards).
  -- Returns true, or false + the reason. Called from queued tasks only.
  function G.itemLog(state, item, count, delay)
    local ok, err = G.call(state, "AddItemGetLog_ToClient", { StaticItemId = FName(item), Num = count }, delay or 0.0)
    if not ok then return false, tostring(err) end
    return true
  end

  -- ---------------------------------------------------------------- roster and level cap (supposed paths)

  -- One slot's Pal level: slot.Handle -> TryGetIndividualParameter() -> GetLevel() (a worker slot, a Palbox slot and a party slot are
  -- the same PalIndividualCharacterSlot). Returns the level; or nil, "empty"; or nil, "failed", why (a step, named).
  local function slotLevel(slot)
    local handle = G.readObj(slot, "Handle")
    if not handle then return nil, "empty" end
    local okp, param = G.call(handle, "TryGetIndividualParameter")
    local level
    if okp and G.valid(param) then
      local okl, v = G.call(param, "GetLevel")
      if okl and type(v) == "number" then level = v end
      if level == nil then pcall(function() level = param.SaveParameter.Level end) end
    end
    if type(level) == "number" then return level end
    return nil, "failed", okp and "step 5: the Pal's parameter object has no readable level" or "step 5: Handle:TryGetIndividualParameter() failed"
  end

  -- The worker Pals of a base: PalBaseCampModel.WorkerDirector -> PalBaseCampWorkerDirector.CharacterContainer ->
  -- SlotArray -> each slot's Handle:TryGetIndividualParameter() -> GetLevel(). Read in the class map and the modding
  -- kit headers, never run. Returns the levels and an info table { slots, read, empty, failed, why, path }; when a
  -- step above the slots fails, levels is nil and info.why names the step.
  function G.roster(model)
    local info = { path = "WorkerDirector.CharacterContainer.SlotArray[i].Handle:TryGetIndividualParameter():GetLevel()", slots = 0, read = 0, empty = 0, failed = 0 }
    local wd = G.readObj(model, "WorkerDirector")
    if not wd then info.why = "step 1 failed: PalBaseCampModel.WorkerDirector is not readable"; return nil, info end
    local cc = G.readObj(wd, "CharacterContainer")
    if not cc then info.why = "step 2 failed: WorkerDirector.CharacterContainer is not readable"; return nil, info end
    local okA, arr = pcall(function() return cc.SlotArray end)
    local okN, n = false, nil
    if okA and arr ~= nil then okN, n = pcall(function() return #arr end) end
    if not (okN and type(n) == "number") then info.why = "step 3 failed: CharacterContainer.SlotArray has no readable length"; return nil, info end
    info.slots = n
    local levels = {}
    for i = 1, math.min(n, MAX_SLOTS) do
      local slot
      if not pcall(function() slot = arr[i] end) or not G.valid(slot) then
        info.failed = info.failed + 1
        info.why = info.why or "step 4: a slot is not readable"
      else
        local level, kind, why = slotLevel(slot)
        if level then
          levels[#levels + 1] = level
          info.read = info.read + 1
        elseif kind == "empty" then
          info.empty = info.empty + 1
        else
          info.failed = info.failed + 1
          info.why = info.why or why
        end
      end
    end
    return levels, info
  end

  -- ---------------------------------------------------------------- a player's Pals: Palbox and party (supposed paths)

  -- A field that is an array: the array and its length, or nil.
  local function arrayOf(obj, field)
    local okA, arr = pcall(function() return obj[field] end)
    if not okA or arr == nil or G.missing(arr) then return nil end
    local okN, n = pcall(function() return #arr end)
    if okN and type(n) == "number" then return arr, n end
    return nil
  end

  -- The container of a player's party. PalPlayerState.OtomoData is an Object the class map does not type; its likely class
  -- PalPlayerOtomoData holds only OtomoCharacterContainerId (a PalContainerId: ID, a guid), so the container is looked up by that id
  -- in PalCharacterContainerManager.ContainerMap_InServer. A field CharacterContainer on OtomoData itself (the holder's name for
  -- it) is tried first. Never run. Returns the container, or nil + the failing step.
  local function partyContainer(state)
    local od = G.readObj(state, "OtomoData")
    if not od then return nil, "party step 1 failed: PalPlayerState.OtomoData is not readable" end
    local direct = G.readObj(od, "CharacterContainer")
    if direct then return direct end
    local okId, id = G.read(od, "OtomoCharacterContainerId")
    local guid
    if okId and id ~= nil and not G.missing(id) then
      local okg, inner = pcall(function() return id.ID end)
      guid = okg and G.guidOf(inner) or nil
    end
    if not guid then return nil, "party step 2 failed: OtomoData has no CharacterContainer and no readable OtomoCharacterContainerId" end
    local mgr = G.live("PalCharacterContainerManager")[1]
    if not mgr then return nil, "party step 3 failed: PalCharacterContainerManager is not found" end
    local okM, map = G.read(mgr, "ContainerMap_InServer")
    if not okM or map == nil or G.missing(map) then return nil, "party step 3 failed: ContainerMap_InServer is not readable" end
    local want, found = G.guidKey(guid), nil
    pcall(function()
      map:ForEach(function(k, v)
        if found then return end
        local okk, kg = pcall(function() return G.guidOf(k:get().ID) end)
        if okk and kg and G.guidKey(kg) == want then
          local okv, o = pcall(function() return v:get() end)
          if okv and G.valid(o) then found = o end
        end
      end)
    end)
    if not found then return nil, "party step 4 failed: the party container is not in ContainerMap_InServer" end
    return found
  end

  -- Reads up to `room` slots of `arr` (length n) into levels; counts them in info[bucket]. Returns the slots looked at.
  local function readPalSlots(arr, n, room, levels, info, bucket)
    local take = math.max(0, math.min(n, room))
    if n > take then info.capped = true end
    for i = 1, take do
      local slot
      if not pcall(function() slot = arr[i] end) or not G.valid(slot) then
        info.failed = info.failed + 1
        info.why = info.why or "step 4: a slot is not readable"
      else
        local level, kind, why = slotLevel(slot)
        if level then
          levels[#levels + 1] = level
          info[bucket] = info[bucket] + 1
        elseif kind == "empty" then
          info.empty = info.empty + 1
        else
          info.failed = info.failed + 1
          info.why = info.why or why
        end
      end
    end
    info.slots = info.slots + take
    return take
  end

  -- The levels of one player's Pals, from his PalPlayerState: the party first, then the Palbox, at most R.PALBOX_SLOTS slots in all.
  -- The Palbox is PalPlayerState.PalStorage (PalPlayerDataPalStorage): CachedNonEmptySlots_InServer (an array of slots) when it is
  -- readable and not empty, else TargetContainer.SlotArray. Its PalDimensionStorage is never read (the Dimensional Pal Storage does
  -- not count). Every slot is read the way G.roster reads a worker slot. Returns the levels and info { party, box, slots, empty,
  -- failed, capped, source, why, steps }; `steps` holds one text per failing step. Never run.
  function G.playerPals(state)
    local levels = {}
    local info = { party = 0, box = 0, slots = 0, empty = 0, failed = 0, steps = {} }
    local function step(text) info.steps[#info.steps + 1] = text end
    if state == nil then step("the player has no PalPlayerState"); return levels, info end
    local room = R.PALBOX_SLOTS
    local pc, pwhy = partyContainer(state)
    if pc then
      local arr, n = arrayOf(pc, "SlotArray")
      if arr then room = room - readPalSlots(arr, n, room, levels, info, "party")
      else step("party step 5 failed: the party container's SlotArray has no readable length") end
    else
      step(pwhy)
    end
    local ps = G.readObj(state, "PalStorage")
    if not ps then
      step("box step 1 failed: PalPlayerState.PalStorage is not readable")
    else
      local arr, n = arrayOf(ps, "CachedNonEmptySlots_InServer")
      info.source = "CachedNonEmptySlots_InServer"
      if not arr or n == 0 then
        local tc = G.readObj(ps, "TargetContainer")
        local sarr, sn
        if tc then sarr, sn = arrayOf(tc, "SlotArray") end
        if sarr then
          arr, n, info.source = sarr, sn, "TargetContainer.SlotArray"
        elseif not arr then
          step("box step 2 failed: neither CachedNonEmptySlots_InServer nor TargetContainer.SlotArray is readable")
        end
      end
      if arr then readPalSlots(arr, n, room, levels, info, "box") end
    end
    if info.failed > 0 then step(info.failed .. " slot(s) could not be read (" .. tostring(info.why) .. ")") end
    return levels, info
  end

  -- The game's own level cap: PalGameSetting.CharacterMaxLevel (class map). Returns a number or nil + reason.
  function G.levelCap()
    local function try(o)
      if not G.valid(o) then return nil end
      local v = G.readNum(o, "CharacterMaxLevel")
      if v and v >= 1 and v <= 500 then return math.tointeger(math.floor(v)) end
      return nil
    end
    local util, mgr = G.find(G.PATHS.utility), G.manager()
    if util and mgr then
      local ok, s = G.call(util, "GetGameSetting", mgr)
      if ok then
        local v = try(s)
        if v then return v end
      end
    end
    for _, cls in ipairs({ "PalGameSetting", "BP_PalGameSetting_C" }) do
      local ok, list = pcall(FindAllOf, cls)
      if ok then
        for _, o in ipairs(list or {}) do
          local v = try(o)
          if v then return v end
        end
      end
    end
    return nil, "PalGameSetting.CharacterMaxLevel is not readable"
  end

  -- ---------------------------------------------------------------- the dead boss

  -- CharacterID text of a character actor (the path the probe used for the dead raiders), or nil.
  -- A dead raider's body goes after `seconds`: the engine's own life span (AActor.SetLifeSpan), whose removal reaches every
  -- player. Called from a queued task, never in the death frame. True when the call went through.
  function G.removeBodyAfter(actor, seconds)
    if not G.valid(actor) then return false end
    local ok = pcall(function() actor:SetLifeSpan(seconds + 0.0) end)
    return ok
  end

  -- The game's own fade of a character: EPalVisualEffectID FadeOut (4), whose BP_VisualEffect_Fadeout lowers its opacity over
  -- G.FADE_SECONDS (its Time, 1 s by default). The component sends it to the server, then to every player (AddVisualEffect_ToALL).
  -- Seen on a dead raider on the server, 2026-12-13 (PK: "Oui il fade out!"). Called from a queued task. True when the call went
  -- through; on a dedicated server it returns nothing, as the game's own call does.
  G.FADE_SECONDS, G.FADE_OUT = 1, 4
  function G.fadeOut(actor)
    local comp = G.readObj(actor, "VisualEffectComponent")
    if not comp then return false end
    local ok = pcall(function() comp:AddVisualEffect(G.FADE_OUT, {}) end)
    return ok
  end

  function G.characterId(actor)
    local comp = G.readObj(actor, "CharacterParameterComponent")
    if not comp then return nil end
    local ip = G.readObj(comp, "IndividualParameter")
    if not ip then return nil end
    local okp, sp = G.read(ip, "SaveParameter")
    if not okp or sp == nil then return nil end
    local id = G.readStr(sp, "CharacterID")
    if id == "?" then return nil end
    return id
  end

  -- Follow-up scan (log only): how many characters exist, how many carry the boss id, how many a GYM_ id.
  -- The probe's own scan path (PalCharacter, then the CharacterID of each). Returns scanned, boss, gym.
  function G.scanBoss(bossId)
    local scanned, boss, gym = 0, 0, 0
    local want = tostring(bossId):lower()
    for _, actor in ipairs(G.live("PalCharacter")) do
      if scanned >= 5000 then break end
      scanned = scanned + 1
      local id = G.characterId(actor)
      if id then
        if id:lower() == want then boss = boss + 1 end
        if id:sub(1, 4) == "GYM_" then gym = gym + 1 end
      end
    end
    return scanned, boss, gym
  end

  -- ---------------------------------------------------------------- the negotiator

  -- The negotiator of a visitor incident: the visitor incident's MemberController holds the AI controller of each visitor; the
  -- controller's pawn is the character, and the negotiator is the one whose actor has a PalNegotiatorComponent (the game's own
  -- way: BP_PalIncidentInvaderVisitorNPC.OnAllCharacterSpawned and FNBP_NPCVisitorCancelInvader do GetPawn, then
  -- GetComponentByClass(PalNegotiatorComponent)). Returns { actor, comp } or nil and why. Called from a queued task, never in a frame.
  function G.negotiatorOf(inc)
    local class = G.find("/Script/Pal.PalNegotiatorComponent")
    if not class then return nil, "PalNegotiatorComponent is not loaded" end
    local ok, arr = pcall(function() return inc.MemberController end)
    if not ok or arr == nil or G.missing(arr) then return nil, "MemberController unreadable" end
    local okn, n = pcall(function() return #arr end)
    if not okn or type(n) ~= "number" then return nil, "MemberController length unreadable" end
    if n < 1 then return nil, "no member controller yet" end
    for i = 1, math.min(n, MAX_MEMBERS) do
      local ctl
      if pcall(function() ctl = arr[i] end) and G.valid(ctl) then
        local okp, pawn = G.call(ctl, "K2_GetPawn")
        if okp and G.valid(pawn) then
          local okc, comp = G.call(pawn, "GetComponentByClass", class)
          if okc and G.valid(comp) then return { actor = pawn, comp = comp } end
        end
      end
    end
    return nil, "no spawned visitor has a negotiator component yet"
  end

  -- Write one number field and read it back. Returns ok (the write raised nothing), the value read back (or nil). The only writes
  -- of this file outside the raid's member array: a negotiator's InvaderCancelCost.
  function G.writeNumber(obj, field, value)
    local ok, err = pcall(function() obj[field] = value end)
    if not ok then return false, nil, tostring(err) end
    return true, G.readNum(obj, field)
  end

  -- End a visitor incident through the game's own Finish (PalIncidentBase, the call the manager uses on an incident it cannot
  -- use), and remove the visitor's body when it is still standing. Called from queued tasks only.
  function G.finishIncident(inc) return G.call(inc, "Finish") end
  function G.destroyActor(actor) return G.call(actor, "K2_DestroyActor") end

  -- ---------------------------------------------------------------- the announcement

  -- One system message to the players: UPalUtility.SendSystemAnnounce(WorldContextObject, FString Message), a static
  -- BlueprintCallable function (Palworld Modding Kit header PalUtility.h, `facts/pmk/`; its name is also in the 1.0.5 exe strings;
  -- a public server-only mod, PED, calls it the same way, through the Default__PalUtility object and the PalGameStateInGame
  -- as world context). NEVER RUN BY THIS MOD ON A SERVER. By its name it shows to every connected player (not checked). The text is a plain Lua string
  -- (the loader writes a Lua string into an FString). The caller queues it on a timer: never call this inside a hook frame.
  -- Returns true, or false + the reason.
  function G.announce(text)
    local util = G.find(G.PATHS.utility)
    if not util then return false, "Default__PalUtility is not found" end
    local ctxObj = G.live("PalGameStateInGame")[1] or G.manager()
    if not ctxObj then return false, "no world context object (PalGameStateInGame) was found" end
    local ok, err = G.call(util, "SendSystemAnnounce", ctxObj, text)
    if not ok then return false, tostring(err) end
    return true
  end

  -- ---------------------------------------------------------------- developer raid request

  local function gidTable(g) return { A = g.A, B = g.B, C = g.C, D = g.D } end

  -- Observer of a base in manager.Observers, matched by the value's TargetBaseCampID, then by the key.
  function G.findObserver(mgr, gid)
    local byValue, byKey
    pcall(function()
      mgr.Observers:ForEach(function(k, v)
        local okv, o = pcall(function() return v:get() end)
        if not (okv and G.valid(o)) then return end
        local okg, tid = G.read(o, "TargetBaseCampID")
        local vg = okg and G.guidOf(tid) or nil
        if vg and not byValue and G.guidKey(vg) == G.guidKey(gid) then byValue = o end
        local okk, kv = pcall(function() return k:get() end)
        local kg = okk and G.guidOf(kv) or nil
        if kg and not byKey and G.guidKey(kg) == G.guidKey(gid) then byKey = o end
      end)
    end)
    return byValue or byKey
  end

  -- Fact 6: manager:RequestIncidentInvaderEnemy(baseId, observer), the native route. Developer use only.
  function G.requestRaid(base)
    local mgr = G.manager()
    if not mgr then return false, "invader manager not found" end
    if not base.gid then return false, "base has no readable id" end
    local obs = G.findObserver(mgr, base.gid)
    if not obs then return false, "no observer for this base in manager.Observers" end
    local okI, invading = G.read(obs, "bIsInvading")
    if okI and invading == true then return false, "this base is being raided (its observer says bIsInvading)" end
    X.log("raid INTENT: manager:RequestIncidentInvaderEnemy(base " .. tostring(base.index) .. ", its observer)")
    local ok, ret = G.call(mgr, "RequestIncidentInvaderEnemy", gidTable(base.gid), obs)
    if not ok then return false, "call failed: " .. tostring(ret) end
    return true, "call returned " .. G.str(ret)
  end

  -- ---------------------------------------------------------------- the raiders that fight back (src/fight.lua)

  -- The controller that owns a component (the damage-reaction component sits on the AI controller, whose owner it is), or nil.
  function G.ownerOf(comp)
    local ok, o = G.call(comp, "GetOwner")
    if ok and G.valid(o) then return o end
    return nil
  end

  -- The AI controllers of a raid's members (the incident's MemberController array): a list of { index, ctl } for the valid ones,
  -- and the length of the array. Nil and why when the array cannot be read. Called from a queued task, never in a frame.
  function G.memberControllers(inc)
    local ok, arr = pcall(function() return inc.MemberController end)
    if not ok or arr == nil or G.missing(arr) then return nil, "MemberController unreadable" end
    local okn, n = pcall(function() return #arr end)
    if not okn or type(n) ~= "number" then return nil, "MemberController length unreadable" end
    local out = {}
    for i = 1, math.min(n, MAX_MEMBERS) do
      local ctl
      if pcall(function() ctl = arr[i] end) and G.valid(ctl) then out[#out + 1] = { index = i, ctl = ctl } end
    end
    return out, n
  end

  -- The march of a controller: its current AI action when that is the invaders' march (BP_AIAction_invader_March_C), else nil.
  -- The action component is found the game's own way (GetComponentByClass of PalAIActionComponent, as BP_MonsterAIController_Invader does).
  function G.marchAction(ctl)
    local class = G.find("/Script/Pal.PalAIActionComponent")
    if not class then return nil end
    local okc, comp = G.call(ctl, "GetComponentByClass", class)
    if not okc or not G.valid(comp) then return nil end
    local oka, act = G.call(comp, "GetCurrentAction_BP")
    if not oka or not G.valid(act) then return nil end
    if G.className(act) ~= "BP_AIAction_invader_March_C" then return nil end
    return act
  end

  -- A marching raider turned to a fight: the controller stops walking, then the march action starts its combat mode (the two calls the
  -- game makes on arrival, without its OnInvaderArrived). True when both went through.
  function G.fight(ctl, act)
    if not G.call(ctl, "StopMovement") then return false end
    return (G.call(act, "StartCombatMode"))
  end

  -- The goal spot of a march (BP_AIAction_invader_March_C.MarchGoalPosition) as plain numbers, or nil.
  function G.marchGoal(act)
    local ok, v = G.read(act, "MarchGoalPosition")
    if not ok then return nil end
    return G.vec(v)
  end

  function G.pawnOf(ctl)
    local ok, p = G.call(ctl, "K2_GetPawn")
    if ok and G.valid(p) then return p end
    return nil
  end

  -- A raider sent back to its march: the controller's own Blueprint march starter, the call the game makes once per raider when it
  -- spawns (BP_PalIncidentInvaderEnemy.OnCharacterSpawned; the game's own spelling for the Pals' controller). Returns true, or false
  -- and why.
  G.MARCH_CALLS = { BP_MonsterAIController_Invader_C = "StartMartch", BP_NPCAIController_Invader_C = "StartMarch" }
  function G.march(ctl, goal)
    local cls = G.className(ctl)
    local fn = G.MARCH_CALLS[cls]
    if not fn then return false, "no march call known for " .. cls end
    local ok, err = G.call(ctl, fn, { X = goal.x, Y = goal.y, Z = goal.z })
    if not ok then return false, fn .. " raised: " .. tostring(err) end
    return true
  end

  X.game = G
  return G
end
