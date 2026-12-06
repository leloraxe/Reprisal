-- Reprisal: the developer file interface. Loaded as `return function(X) ... end`, started by main ONLY when
-- config.dev is true: with dev off this file is not even loaded, no command file is opened and no timer polls.
-- Protocol (the probe's): Scripts/cmd.txt in, one line `<id> <verb> [args]`; Scripts/reply.txt out, one line
-- `<id> OK|ERR <text>` per command. Verbs: status, bases, roster <base>, level <base>, beaten <base>, raid <base>, force [name|off],
-- announce <text>.
return function(X)
  local R, G, B, T, cfg = X.rules, X.game, X.boss, X.text, X.cfg
  local D = {}
  local handlers = {}
  local cmdPath, replyPath = X.scripts .. "cmd.txt", X.scripts .. "reply.txt"
  local lastId
  local handle
  local stopped = false

  local function baseArg(args, name)
    if #args ~= 1 then return nil, "usage: " .. name .. " <base>" end
    local i, err = T.parseInt(args[1], 1, 64)
    if not i then return nil, "bad base index: " .. tostring(err) end
    local bases = G.bases()
    local base = bases[i]
    if not base then return nil, "no base " .. i .. " (" .. #bases .. " bases)" end
    return base, bases
  end

  handlers.status = function()
    local hs = {}
    for _, s in ipairs(X.hooks.status()) do hs[#hs + 1] = s.name .. "=" .. s.status end
    local p = X.prep
    local nb = 0
    for _ in pairs(p.bosses) do nb = nb + 1 end
    return true, string.format("%s | hooks: %s | tracked raids=%d waves=%d bosses=%d loots=%d visits ignored=%d | checks: waves=%s bosses=%d loot lines=%d | config: chance=%s+%s min=%d max=%d radius=%s goons=%s/%d gate=%s/%s lootTo=%s",
      R.VERSION, table.concat(hs, " "), X.tracker:count(), X.stats.waves, X.stats.bosses, X.stats.loots, X.stats.visits,
      tostring(p.wavesReady), nb, p.lootPlan and p.lootPlan.lines or 0, T.fmt(cfg.chanceStart), T.fmt(cfg.chanceStep), cfg.minLevel, cfg.maxLevel, T.fmt(cfg.playerRadiusCm),
      tostring(cfg.raiseGoons), cfg.goonLevelOffset, tostring(cfg.requireBeaten), cfg.gateUnreadable, cfg.lootTo)
  end

  handlers.bases = function()
    local bases = G.bases()
    local all = G.players()
    local parts = {}
    for _, b in ipairs(bases) do
      local n = 0
      for _, e in ipairs(all) do if R.within(e.pos, b.pos, cfg.playerRadiusCm) then n = n + 1 end end
      parts[#parts + 1] = string.format("base %d: level=%s players in radius=%d", b.index, T.fmt(b.level), n)
    end
    return true, string.format("%d base(s), %d player(s) connected | %s", #bases, #all, table.concat(parts, " ; "))
  end

  handlers.roster = function(args)
    local base, err = baseArg(args, "roster")
    if not base then return false, err end
    local levels, info = G.roster(base.model)
    if not levels then return false, "roster not read: " .. tostring(info.why) end
    local top = R.topLevels(levels, R.TOP_PALS)
    return true, string.format("%d worker Pal(s) read by %s | slots=%d empty=%d failed=%d%s | top %d levels: %s", info.read, info.path, info.slots,
      info.empty, info.failed, info.why and (" first problem: " .. info.why) or "", #top, table.concat(top, ","))
  end

  handlers.level = function(args)
    local base, err = baseArg(args, "level")
    if not base then return false, err end
    local level, d = B.computeLevel(base)
    local notes = #d.notes > 0 and (" | notes: " .. table.concat(d.notes, "; ")) or ""
    if not level then return false, "no level: " .. tostring(d.reason) .. notes end
    return true, B.levelText(d) .. " | goon target " .. d.goonTarget .. notes
  end

  -- For each mapped boss: yes / no / unreadable, how many members of the raided clan are online, which paths answered, and the
  -- tower names found in their flags (the only way to see how the game keys a tower boss). No player name, id or address.
  handlers.beaten = function(args)
    local base, err = baseArg(args, "beaten")
    if not base then return false, err end
    local ids, byId = {}, {}
    for faction, id in pairs(X.prep.bosses) do ids[#ids + 1] = id; byId[id] = faction end
    table.sort(ids)
    if #ids == 0 then return false, "no boss is mapped (see status)" end
    local d = B.evaluateGate(base, ids)
    local parts = {}
    for _, id in ipairs(ids) do parts[#parts + 1] = id .. " (" .. byId[id] .. ") = " .. d.byBoss[id].answer end
    local g = d.byBoss[ids[1]]
    return true, string.format("%s | online clan members=%d of %d connected | clan read for %d by %s | flags read for %d by %s | tower names seen in their flags: %s%s | requireBeaten=%s gateUnreadable=%s",
      table.concat(parts, " ; "), g.counts.online, d.connected, d.clanRead, G.CLAN_PATH, d.flagsRead, G.FLAG_PATH,
      #d.keys > 0 and table.concat(d.keys, ",") or "none", #d.notes > 0 and (" | notes: " .. table.concat(d.notes, "; ")) or "",
      tostring(cfg.requireBeaten), cfg.gateUnreadable) .. string.format(" | alpha flags read for %d, defeated (true) keys %d: %s",
      d.alphaRead or 0, #d.alphaKeys, #d.alphaKeys > 0 and table.concat(d.alphaKeys, ",", 1, math.min(#d.alphaKeys, 80)) or "none")
  end

  handlers.raid = function(args)
    local base, bases = baseArg(args, "raid")
    if not base then return false, bases end
    for _, inc in ipairs(G.incidents()) do
      local t = G.targetBase(inc, bases)
      if t and t.index == base.index then return false, "refused: a live raid already targets base " .. base.index end
    end
    local near = G.playersNear(base.pos, cfg.playerRadiusCm)
    if #near < 1 then return false, "refused: no player stands in base " .. base.index .. " (the request only works with a player there)" end
    local ok, text = G.requestRaid(base)
    return ok, text
  end

  -- The game's own "force this raid" switch (UPalDebugSetting.ForceOccurInvaderName). `force` reads it, `force <name>` writes a
  -- group name or a row name as given, `force off` clears it. Whether a shipping build obeys it is what a raid after it shows.
  handlers.force = function(args)
    local o, how = G.debugSetting()
    if not o then return false, "PalDebugSetting " .. how end
    if #args > 1 then return false, "usage: force [<group or row name> | off]" end
    if #args == 1 then
      local name = args[1] == "off" and "None" or args[1]
      if not name:match("^[%w_]+$") then return false, "bad name: letters, digits and _ only" end
      if not G.setForceInvader(o, name) then return false, "ForceOccurInvaderName not written or not read back as " .. name end
    end
    local parts = {}
    for _, f in ipairs(G.DEBUG_FIELDS) do parts[#parts + 1] = f .. "=" .. G.readStr(o, f) end
    local known = {}
    for g in pairs(X.prep.firstRows or {}) do known[#known + 1] = g end
    table.sort(known)
    return true, string.format("%s by %s | %s | groups: %s", #args == 1 and "written" or "read", how, table.concat(parts, " "),
      #known > 0 and table.concat(known, ",") or "not listed (bossChoice faction and waveChange off)")
  end

  -- Try the game's own announcement function with a text of the developer's choosing (config.announce does not matter here: this
  -- is the way to try it before it is switched on). The call is queued like the real one, never run inside this poll.
  handlers.announce = function(args)
    local text = table.concat(args, " ")
    if not R.validAnnounceText(text) then return false, "usage: announce <text> (printable ASCII, 1 to 200 characters)" end
    if not G.later(B.DEFER_MS, function() B.sendAnnounce(text, true) end) then return false, "the game-thread timer could not be set" end
    return true, "queued: the result is in reprisal.log (\"announcement sent\" or \"announcement FAILED\")"
  end

  local function appendLine(path, line)
    pcall(function()
      local f = io.open(path, "a")
      if f then
        f:write(line .. "\n")
        f:close()
      end
    end)
  end

  local function reply(id, ok, text)
    local line = T.reply(id, ok, text)
    appendLine(replyPath, line)
    X.log("dev reply " .. line:sub(#tostring(id) + 2))
  end

  local function pollOnce()
    if stopped then return end
    local f = io.open(cmdPath, "r")
    if not f then return end
    local data = f:read("a") or ""
    f:close()
    local removed = os.remove(cmdPath)
    local line = data:match("[^\r\n]+")
    if not line then X.log("dev: cmd.txt was empty, ignored"); return end
    local cmd, err, badId = T.parseCommand(line)
    if not cmd then
      X.log("dev: bad command line: " .. tostring(err))
      reply(badId or "?", false, err)
      return
    end
    if cmd.id == lastId then X.log("dev: command id " .. cmd.id .. " was already run, ignored"); return end
    lastId = cmd.id
    if not removed then X.log("dev: warning, cmd.txt could not be removed; the id guard stops a second run") end
    -- the text of `announce` is free (a developer may type anything): the log keeps its size, not its words
    X.log("dev: command " .. cmd.verb .. (#cmd.args > 0 and (" " .. (cmd.verb == "announce" and ("<text of " .. #cmd.args .. " word(s)>") or table.concat(cmd.args, " "))) or ""))
    local fn = handlers[cmd.verb]
    if not fn then reply(cmd.id, false, "unknown verb '" .. cmd.verb .. "' (status bases roster level beaten raid force announce)"); return end
    local ok, rok, text = pcall(fn, cmd.args)
    if not ok then rok, text = false, "internal error: " .. tostring(rok) end
    reply(cmd.id, rok == true, text)
  end

  local function poll()
    local ok, err = pcall(pollOnce)
    if not ok then pcall(X.log, "dev poll error: " .. tostring(err)) end
  end

  function D.start()
    local ok, h = pcall(LoopInGameThreadWithDelay, 1000, poll)
    if ok then
      handle = h
      X.log("developer file interface ON: Scripts/cmd.txt is read once a second (config.dev = true)")
    else
      X.log("developer file interface NOT started: " .. tostring(h))
    end
  end

  function D.stop()
    stopped = true
    if handle then pcall(CancelDelayedAction, handle) end
  end

  D.handlers = handlers
  X.dev = D
  return D
end
