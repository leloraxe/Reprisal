-- Reprisal: the settings of each world, kept beside config.lua in world-settings.ini (plain data, never run as code).
-- Loaded as `return function(X) ... end`. A world that has no section takes the values of config.lua. The file is read ONCE,
-- at the first need, and written whole: beside it first, then renamed over it (remove, then rename, when the platform
-- refuses to rename onto a file). No world key and no path ever goes into a log line.
return function(X)
  local R, G, cfg = X.rules, X.game, X.cfg
  local W = {}
  local path = X.root .. "world-settings.ini"
  local tmp = path .. ".new"
  -- what config.lua says, kept apart: the seventeen fields of cfg are rewritten when a world brings its own
  local base = { chanceStart = cfg.chanceStart, chanceStep = cfg.chanceStep, maxLevel = cfg.maxLevel, minLevel = cfg.minLevel, levelBonus = cfg.levelBonus,
    requireBeaten = cfg.requireBeaten, announce = cfg.announce, bossCancelPercent = cfg.bossCancelPercent, bossChoice = cfg.bossChoice,
    alphas = cfg.alphas, alphaChance = cfg.alphaChance, alphasAnyRegion = cfg.alphasAnyRegion, raiseGoons = cfg.raiseGoons, enhancedChance = cfg.enhancedChance, raidSizeMax = cfg.raidSizeMax, raidGrowth = cfg.raidGrowth, enhancedBoss = cfg.enhancedBoss, fightBack = cfg.fightBack, lootBonus = cfg.lootBonus }
  local defaults = R.worldDefaults(base)
  local worlds, loaded, unusable = {}, false, nil
  local applied   -- nil: nothing put into cfg yet; "": config.lua; a world key: that world's own values

  W.PATH = path

  -- The whole text of a file, or nil and whether the file is simply not there (errno 2).
  local function readAll(p)
    local f, err, code = io.open(p, "rb")
    if not f then return nil, code == 2 or code == nil, err end
    local text = f:read("a")
    f:close()
    return text, false
  end

  local function load()
    if loaded then return end
    loaded = true
    local text, absent, err = readAll(path)
    if text == nil and absent then text, absent, err = readAll(tmp) end   -- a write cut between the remove and the rename
    if text == nil then
      if not absent then
        unusable = tostring(err)
        X.log("world settings: world-settings.ini cannot be read (" .. unusable .. "): config.lua decides for every world, and the file is left as it is")
      end
      return
    end
    local map, why, converted = R.parseWorlds(text)
    if not map then
      unusable = why
      X.log("world settings: world-settings.ini cannot be used (" .. why .. "): config.lua decides for every world, and the file is left as it is")
      return
    end
    worlds = map
    for _ = 1, converted or 0 do
      X.log("world settings: a world had alphas off on the older page (Alphas per raid: Off): its alpha chance is 0% now")
    end
  end

  -- What the page shows for a world, and whether these are the world's own values (false: those of config.lua).
  function W.get(id)
    load()
    local key = R.worldKey(id)
    local own = key and worlds[key] or nil
    return R.worldClean(own, defaults), own ~= nil
  end

  -- Keep one world's values. Returns true, or false and why. A file that could not be read is never written over.
  function W.save(id, values)
    load()
    local key = R.worldKey(id)
    if not key then return false, "this is not a world" end
    if unusable then return false, "world-settings.ini could not be read (" .. unusable .. "), it is left as it is" end
    local out, n = {}, 0
    for k, v in pairs(worlds) do out[k] = R.worldClean(v, defaults) end
    out[key] = R.worldClean(values, defaults)
    for _ in pairs(out) do n = n + 1 end
    if n > R.MAX_WORLDS then return false, "more than " .. R.MAX_WORLDS .. " worlds" end
    local f, err = io.open(tmp, "wb")
    local ok = false
    if f then
      local wrote = f:write(R.worldsText(out))
      local closed = f:close()
      ok = wrote ~= nil and closed ~= nil and closed ~= false
    end
    if ok then
      local moved, why = os.rename(tmp, path)
      if not moved then
        pcall(os.remove, path)
        moved, why = os.rename(tmp, path)
      end
      ok = moved ~= nil and moved ~= false
      err = why
    end
    if not ok then return false, "world-settings.ini could not be written (" .. tostring(err) .. ")" end
    worlds = out
    applied = nil   -- the running world may be the one that changed: its values are put into cfg again at the next raid
    return true
  end

  -- Put the running world's values into the config the raid code reads. Called OUTSIDE any hook frame (it asks the game which
  -- world runs), from the raid's preparation. One log line each time the answer changes, none otherwise.
  function W.sync()
    load()
    local id = R.worldKey(G.worldId())
    local own = id and worlds[id] or nil
    local want = own and id or ""
    if applied == want then return false end
    applied = want
    local values = own and R.worldClean(own, defaults) or nil
    local o = values and R.worldOverlay(base, values) or base
    cfg.chanceStart, cfg.chanceStep, cfg.maxLevel = o.chanceStart, o.chanceStep, o.maxLevel
    cfg.levelBonus = o.levelBonus
    cfg.requireBeaten, cfg.announce = o.requireBeaten, o.announce
    cfg.bossCancelPercent = o.bossCancelPercent
    cfg.bossChoice = o.bossChoice
    cfg.alphasAnyRegion = o.alphasAnyRegion
    cfg.alphaChance = o.alphaChance
    cfg.raiseGoons, cfg.fightBack, cfg.lootBonus = o.raiseGoons, o.fightBack, o.lootBonus
    cfg.enhancedChance, cfg.raidSizeMax, cfg.raidGrowth = o.enhancedChance, o.raidSizeMax, o.raidGrowth
    cfg.enhancedBoss = o.enhancedBoss
    if cfg.fightBack and X.hooks and X.hooks.wantHit then X.hooks.wantHit() end   -- a world that turns it on over a config that has it off
    X.log(values and ("world settings: this world has its own (World Settings page): " .. R.worldLine(values))
      or "world settings: none kept for this world, config.lua decides")
    return true
  end

  X.world = W
  return W
end
