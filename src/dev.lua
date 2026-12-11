-- Reprisal: the developer file interface. Loaded as `return function(X) ... end`, started by main ONLY when
-- config.dev is true: with dev off this file is not even loaded, no command file is opened and no timer polls.
-- Protocol (the probe's): Scripts/cmd.txt in, one line `<id> <verb> [args]`; Scripts/reply.txt out, one line
-- `<id> OK|ERR <text>` per command. Verbs: status, bases, roster <base>, level <base>, beaten <base>, raid <base> [clan], announce <text>,
-- cards <item> <count> [delay].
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
    return true, string.format("%s | hooks: %s | tracked raids=%d waves=%d bosses=%d loots=%d visits ignored=%d | checks: waves=%s bosses=%d loot lines=%d | config: chance=%s+%s min=%d max=%d radius=%s goons=%s gate=%s/%s lootTo=%s",
      R.VERSION, table.concat(hs, " "), X.tracker:count(), X.stats.waves, X.stats.bosses, X.stats.loots, X.stats.visits,
      tostring(p.wavesReady), nb, p.lootPlan and p.lootPlan.lines or 0, T.fmt(cfg.chanceStart), T.fmt(cfg.chanceStep), cfg.minLevel, cfg.maxLevel, T.fmt(cfg.playerRadiusCm),
      tostring(cfg.raiseGoons), tostring(cfg.requireBeaten), cfg.gateUnreadable, cfg.lootTo)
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

  -- ---------------------------------------------------------------- the forced raid

  D.FORCE_SECONDS = 900   -- a forced raid (`raid <base> <clan>`) waits this long for its raid, then is dropped
  local pending   -- the force waiting for its raid: set by the raid verb, taken by the first raid at its base (D.claim)

  -- At the raid's start, outside any frame (B.prepareRaid): the pending force is taken by the first raid at its base, or dropped
  -- when it waited longer than D.FORCE_SECONDS. A raid claimed keeps it in its record (rec.forced).
  function D.claim(rec, base)
    local f = pending
    if not f then return end
    if X.now() - f.at > D.FORCE_SECONDS then
      pending = nil
      X.log("dev force dropped: no raid came at base " .. f.index .. " within " .. D.FORCE_SECONDS // 60 .. " min")
      return
    end
    if not R.sameGid(f.gid, base.gid) then return end
    pending = nil
    rec.forced = f
    X.log("dev force: this raid at base " .. f.index .. " becomes " .. f.faction .. " with " .. f.bossId)
  end

  -- Hook frame, plain values: is this raid's record one that was claimed? (A raid of Pals claimed turns to the clan too.)
  function D.forced(rec)
    return rec ~= nil and rec.forced ~= nil
  end

  -- At the forced raid's first wave (hook frame, plain values): no roll and no gate, the boss is the clan's. The raid keeps the
  -- game's own waves: writing PalInvaderInfo.WaveMax cannot add one (the game ends a raid at its table's last wave, whatever the
  -- count, and sends no other; seen live twice on 2026-12-06), so the mod never writes it. The
  -- boss comes in that last wave (rec.total) and the members are turned to the clan's own by B.turnRaid, wave by wave.
  function D.decide(rec, group)
    local f = rec.forced
    if not f or rec.decided then return end
    B.count(rec)
    rec.decided = "hit"
    rec.chosenBoss = f.bossId
    rec.bossFaction = f.faction
    local tgroup = R.targetGroup(f.faction, R.raidGrade(group))
    local own = tgroup and X.prep.waves and X.prep.waves[tgroup]
    X.log(string.format("dev force: %s (%s waves) turns to %s (%s waves), boss %s in the game's last wave (%s)", tostring(group), tostring(rec.total or "?"),
      tostring(tgroup or "no group of that grade"), tostring(own or "?"), f.bossId, tostring(rec.total or "?")))
  end

  -- ---------------------------------------------------------------- the negotiator's seams (log lines only)

  local seamsSeen = {}   -- "<incident key>|<seam>" -> true: one line per seam of a visitor

  -- Hook frame, plain values: a visitor incident reached one of the two seams; the line is queued, with the time of the seam.
  function D.visitorSeen(key, seam)
    local id = key .. "|" .. seam
    if seamsSeen[id] then return end
    seamsSeen[id] = true
    local t = X.now()
    G.later(B.DEFER_MS, function()
      local inc = G.incidentByKey(key)
      if not inc then X.log("dev: visitor seam " .. seam .. " at t=" .. t .. ": the incident is not found again"); return end
      local base = G.targetBase(inc, G.bases())
      local ids = {}
      for i = 1, (G.memberCount(inc) or 0) do local m = G.memberInfo(inc, i); ids[#ids + 1] = m and m.id or "?" end
      X.log(string.format("dev: visitor seam %s at t=%d: base %s, InvaderType %s, members [%s], chosen row %s", seam, t,
        base and tostring(base.index) or "?", T.fmt(G.readNum(inc, "InvaderType")), table.concat(ids, ","), G.readStr(inc, "ChosenInvaderDataRowName")))
    end)
  end

  -- Queued poll (negotiator.lua, watchVisitor): the negotiator stands; what his component says.
  function D.negotiatorFound(baseText, tries, nz)
    X.log(string.format("dev: negotiator found at base %s after %d poll(s): InvaderCancelCost=%s DestroyBeforeInvadeSeconds=%s FadeOutDestroyDelaySeconds=%s",
      baseText, tries, T.fmt(G.readNum(nz.comp, "InvaderCancelCost")), T.fmt(G.readNum(nz.comp, "DestroyBeforeInvadeSeconds")),
      T.fmt(G.readNum(nz.comp, "FadeOutDestroyDelaySeconds"))))
  end

  -- `raid <base> [<clan>]`: with a clan (Ninja, Police, Labman...), the next raid at that base becomes that clan's raid with
  -- its tower boss, whatever the game drew (D.decide): no roll, no gate; members and title follow the clan, the waves stay the game's own.
  handlers.raid = function(args)
    local clan = #args == 2 and args[2] or nil
    if clan then args = { args[1] } end
    local base, bases = baseArg(args, "raid")
    if not base then return false, (bases or "") .. " (raid <base> [<clan>])" end
    local force
    if clan then
      local bossId = X.prep.bosses[clan]
      if not bossId then
        local known = {}
        for f in pairs(X.prep.bosses) do known[#known + 1] = f end
        table.sort(known)
        return false, "no boss for clan '" .. clan .. "': " .. table.concat(known, ", ")
      end
      if not base.gid then return false, "base " .. base.index .. " has no readable id" end
      force = { gid = { A = base.gid.A, B = base.gid.B, C = base.gid.C, D = base.gid.D }, index = base.index, faction = clan, bossId = bossId, at = X.now() }
    end
    for _, inc in ipairs(G.incidents()) do
      local t = G.targetBase(inc, bases)
      if t and t.index == base.index then return false, "refused: a live raid already targets base " .. base.index end
    end
    local near = G.playersNear(base.pos, cfg.playerRadiusCm)
    if #near < 1 then return false, "refused: no player stands in base " .. base.index .. " (the request only works with a player there)" end
    local ok, text = G.requestRaid(base)
    if ok and force then
      pending = force
      text = text .. " | the next raid at base " .. base.index .. " is forced to " .. clan .. " (" .. force.bossId .. ") for " .. D.FORCE_SECONDS // 60 .. " min"
    end
    return ok, text
  end

  -- Try the game's own announcement function with a text of the developer's choosing (config.announce does not matter here: this
  -- is the way to try it before it is switched on). The call is queued like the real one, never run inside this poll.
  handlers.announce = function(args)
    local text = table.concat(args, " ")
    if not R.validAnnounceText(text) then return false, "usage: announce <text> (printable ASCII, 1 to 200 characters)" end
    if not G.later(B.DEFER_MS, function() B.sendAnnounce(text, true) end) then return false, "the game-thread timer could not be set" end
    return true, "queued: the result is in reprisal.log (\"announcement sent\" or \"announcement FAILED\")"
  end

  -- Show one card of the game's item log on every connected player's screen, with no item given: the way to see what
  -- G.itemLog looks like without a raid. `cards <item> <count> [delay seconds]`. Queued like the loot, never run in this poll.
  handlers.cards = function(args)
    local usage = "usage: cards <item id> <count 1-9999> [delay 0-10 s]"
    if #args < 2 or #args > 3 or not args[1]:match("^[%w_]+$") then return false, usage end
    local n = T.parseInt(args[2], 1, 9999)
    local delay = 0.0
    if args[3] then delay = tonumber(args[3]) end
    if not n or not delay or delay < 0 or delay > 10 then return false, usage end
    local item = args[1]
    if not G.later(B.DEFER_MS, function()
      local sent, failed, why = 0, 0, nil
      for _, p in ipairs(G.connected()) do
        local ok, err = G.itemLog(p.state, item, n, delay)
        if ok then sent = sent + 1 else failed = failed + 1; why = why or err end
      end
      X.log(string.format("dev cards: %s x%d sent to %d player(s), %d failed%s", item, n, sent, failed, why and (": " .. why) or ""))
    end) then return false, "the game-thread timer could not be set" end
    return true, "queued: the result is in reprisal.log (\"dev cards\")"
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
    if not fn then reply(cmd.id, false, "unknown verb '" .. cmd.verb .. "' (status bases roster level beaten raid announce cards)"); return end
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
