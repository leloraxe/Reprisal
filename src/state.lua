-- Reprisal: the rising chance, one counter per clan, kept in a file so a server restart does not reset it.
-- Loaded as `return function(X) ... end`. The file is read ONCE at start (S.load) and written whole from a deferred game-thread
-- timer, never inside a hook frame: a change only marks the state dirty and queues the write.
-- Write beside, then rename over the file; when the rename onto an existing file fails (Wine/Windows), remove it, then rename.
-- No clan key and no player ever goes into a log line: the log says the step and the chance only.
return function(X)
  local R, G, cfg = X.rules, X.game, X.cfg
  local S = {}
  local path = X.root .. "reprisal-state.txt"
  local tmp = path .. ".new"
  local steps = {}        -- clan key -> step (a key is stored only above the first step)
  local dirty, queued, failedBefore = false, false, false
  local full = false

  S.PATH = path

  local function percent(step) return string.format("%d%%", math.floor(R.chanceAt(cfg, step) * 100 + 0.5)) end
  S.percent = percent

  local function readAll(p)
    local f = io.open(p, "rb")
    if not f then return nil end
    local text = f:read("a")
    f:close()
    return text
  end

  -- Read the file once. Missing or broken: every clan starts at the first step, and one line says so.
  function S.load()
    local text = readAll(path)
    local from = "reprisal-state.txt"
    if text == nil then
      text = readAll(tmp)   -- a write that was cut between the remove and the rename leaves the whole new file here
      from = "reprisal-state.txt.new (left by an interrupted write)"
    end
    if text == nil then
      X.log("chance state: no state file yet, every clan starts at the first step (" .. percent(0) .. ")")
      return
    end
    local map, why = R.parseState(text, cfg)
    if not map then
      X.log("chance state: " .. from .. " is broken (" .. tostring(why) .. "), every clan starts at the first step (" .. percent(0) .. ")")
      return
    end
    local n = 0
    for k, v in pairs(map) do if v > 0 then steps[k] = v; n = n + 1 end end
    X.log(string.format("chance state: read %d clan counter(s) above the first step from %s", n, from))
  end

  function S.step(clan) return steps[clan or R.UNKNOWN_CLAN] or 0 end

  function S.chance(clan) return R.chanceAt(cfg, S.step(clan)) end

  local function count()
    local n = 0
    for _ in pairs(steps) do n = n + 1 end
    return n
  end

  function S.write()
    if not dirty then return true end
    local f, err = io.open(tmp, "wb")
    local ok = false
    if f then
      local wrote = f:write(R.stateText(steps))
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
    if ok then
      dirty, failedBefore = false, false
      X.log("chance state saved: " .. count() .. " clan counter(s) above the first step")
    elseif not failedBefore then
      failedBefore = true
      X.log("chance state NOT saved (" .. tostring(err) .. "): the counters live on in memory and the next change tries again")
    end
    return ok
  end

  -- The write is queued on the game thread (delay 0); a second change before it runs rides on the same write.
  local function flushSoon()
    dirty = true
    if queued then return end
    queued = true
    if not G.later(0, function() queued = false; S.write() end) then
      queued = false
      X.log("chance state: the game-thread timer could not be set, the file is not written now")
    end
  end

  -- An eligible raid of this clan got no boss: one step up (never above the step where the chance reaches 1).
  function S.advance(clan)
    clan = clan or R.UNKNOWN_CLAN
    local cur = steps[clan]
    if cur == nil and count() >= R.MAX_CLANS then
      if not full then full = true; X.log("chance state is full (" .. R.MAX_CLANS .. " clans): a clan not in it stays at the first step") end
      return 0
    end
    cur = math.min((cur or 0) + 1, R.maxStep(cfg))   -- read now: a world's own settings may have changed the step
    if cur <= 0 then steps[clan] = nil; return 0 end   -- a step that adds nothing: nothing to keep
    steps[clan] = cur
    flushSoon()
    return cur
  end

  -- A boss was placed: back to the first step.
  function S.reset(clan)
    clan = clan or R.UNKNOWN_CLAN
    if steps[clan] == nil then return 0 end
    steps[clan] = nil
    flushSoon()
    return 0
  end

  function S.count() return count() end

  X.chance = S
  return S
end
