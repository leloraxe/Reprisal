-- Reprisal: start-up checks, hook registration and the hook callbacks: three raid hooks (OnInitialized, the wave start, a raider's
-- death) and, only with config.fightBack, a fourth (a raider was hit). Loaded as `return function(X) ... end`.
-- All the hooks (the fourth is a component's) are Blueprint (script) functions: one callback, after the function body. A callback is wrapped in
-- pcall, returns nothing and never throws. Nothing is registered at load: main starts this from the first
-- game-thread tick, and a function is registered only after StaticFindObject finds it and its flags say it is
-- not native.
return function(X)
  local R, G, B, cfg = X.rules, X.game, X.boss, X.cfg
  local H = {}

  local INV = "/Game/Pal/Blueprint/Incident/Invader/"
  local BASE = INV .. "BP_PalIncidentInvaderBase.BP_PalIncidentInvaderBase_C"
  local ENEMY = INV .. "BP_PalIncidentInvaderEnemy.BP_PalIncidentInvaderEnemy_C"
  -- the damage-reaction component of an AI controller (a Blueprint component; its owner is the controller)
  local HIT = "/Game/Pal/Blueprint/Component/DamageReaction/BP_AIADamageReaction.BP_AIADamageReaction_C"
  local FUNC_NATIVE = 0x400
  local SLOW_AFTER, SLOW_MS, GIVE_UP = 120, 60000, 600

  local tracker = R.newTracker(32)
  X.tracker = tracker
  local entries = {}
  local started = false
  local tries = 0
  local noted, notedCount = {}, 0

  -- One log line per key, so a raid that is ignored does not fill the log with its waves.
  local function once(key, text)
    if noted[key] then return end
    if notedCount > 300 then noted, notedCount = {}, 0 end
    noted[key] = true
    notedCount = notedCount + 1
    X.log(text)
  end

  -- ---------------------------------------------------------------- start-up checks

  -- Read the raid table and check the boss ids and the loot items against the game's tables. Each step that
  -- cannot be done yet is tried again on the next tick. Returns true when everything is done.
  function H.prepare()
    local p = X.prep
    if not p.wavesReady then
      local rows, how = G.waveRows()
      if rows then
        p.waves = R.waveTotals(rows)
        p.wavesReady = true
        local n = 0
        for _ in pairs(p.waves) do n = n + 1 end
        X.log(string.format("raid table read: %d rows, %d groups (%s)", #rows, n, how))
        -- always: any world may switch to Random boss at run time (World Settings), and the dev forced raid turns too
        p.members = R.memberTable(rows)   -- group -> wave -> kinds of member: what a raid turned to another clan is made of
        p.firstRows = R.firstRows(rows)   -- group -> wave-1 row name: the title a turned raid takes (B.retitle)
        local withMembers = 0
        for _ in pairs(p.members) do withMembers = withMembers + 1 end
        X.log(string.format("raid members read: %d of %d groups list their members", withMembers, n))
      else
        once("prep-waves", "raid table not ready yet: " .. tostring(how) .. " (retrying)")
      end
    end
    if not p.bossesChecked then
      if G.monsterExists("None") ~= nil then
        local map, notes = R.checkBosses(cfg.bosses, G.monsterExists)
        for _, n in ipairs(notes) do X.log(n) end
        p.bosses, p.bossesChecked = map, true
        local names = {}
        for f, id in pairs(map) do names[#names + 1] = f .. "=" .. id end
        table.sort(names)
        X.log("bosses kept: " .. (#names > 0 and table.concat(names, " ") or "none"))
      else
        once("prep-bosses", "monster character table not readable yet (retrying)")
      end
    end
    if not p.alphasChecked then
      if not cfg.alphas then
        p.alphas, p.alphasChecked = {}, true
        X.log("alphas: switched off (config.alphas is false), a raid of Pals is only counted")
      elseif X.alphaRaw == nil then
        p.alphas, p.alphasChecked = {}, true
        X.log("alphas: alphas.lua is not loaded, a raid of Pals is only counted")
      elseif G.monsterExists("None") ~= nil then
        local list, notes, info = R.checkAlphas(X.alphaRaw, G.monsterExists, cfg.alphaExcludeSet)
        for _, n in ipairs(notes) do X.log(n) end
        p.alphas, p.alphasChecked = list, true
        X.log(string.format("alphas kept: %d of %d (%d excluded by config.alphaExclude, %d dropped for a reason above)%s", #list, info.total,
          info.excluded, info.total - #list - info.excluded, #list == 0 and ": a raid of Pals is only counted" or ""))
      else
        once("prep-alphas", "alphas: the monster table is not readable yet (retrying)")
      end
    end
    -- the alpha's bonus: its own map drop, from the game's drop table (PK, 2026-12-06), once the alphas and the items are known
    if not p.alphaDropChecked and p.alphasChecked and G.itemExists("None") ~= nil then
      p.alphaDropChecked = true
      if #p.alphas == 0 then
        p.alphaDrop = nil
      else
        local wanted, nIds = {}, 0
        for _, a in ipairs(p.alphas) do
          if not wanted[a.id:lower()] then nIds = nIds + 1 end
          wanted[a.id:lower()] = a.id
        end
        local rows, how = G.dropRows(wanted)
        if not rows then
          X.log("alpha drop: " .. tostring(how) .. ": an alpha's death grants nothing of Reprisal's (the game's own drop stays)")
        else
          local plan, notes = R.alphaDropPlan(rows, G.itemExists)
          for _, n in ipairs(notes) do X.log(n) end
          local ids = 0
          for _ in pairs(plan.byId) do ids = ids + 1 end
          p.alphaDrop = plan
          X.log(string.format("alpha drop read: %d of %d alpha(s) have a drop row (%d line(s), %s): the bonus is a second copy of the alpha's own map drop",
            ids, nIds, plan.lines, how))
        end
      end
    end
    if not p.lootChecked then
      if X.lootRaw == nil then
        p.lootPlan, p.lootChecked = nil, true
        X.log("loot: loot.lua is not loaded, a boss death grants nothing")
      elseif G.itemExists("None") ~= nil then
        local plan, notes = R.checkLootTable(X.lootRaw, G.itemExists)
        for _, n in ipairs(notes) do X.log(n) end
        local nb = 0
        for _ in pairs(plan.brackets) do nb = nb + 1 end
        p.lootPlan, p.lootChecked = plan, true
        X.log(string.format("loot kept: %d line(s) in %d bracket(s), %d dropped for a reason above", plan.lines, nb, #notes))
      else
        once("prep-loot", "item table not readable yet (retrying)")
      end
    end
    return p.wavesReady and p.bossesChecked and p.alphasChecked and p.alphaDropChecked and p.lootChecked
  end

  -- ---------------------------------------------------------------- callbacks

  local function contextObject(args)
    if args.n < 1 or args[1] == nil then return nil end
    local ok, o = pcall(function() return args[1]:get() end)
    if ok and G.valid(o) then return o end
    return nil
  end

  -- A raid is announced: OnInitialized of the incident runs about ten seconds before its first wave, with the incident as
  -- context, the member list still empty, InvaderType already set and the chosen row NOT chosen yet (the real log reads
  -- "chosen=None" there). Inside this frame the mod reads InvaderType and the incident's key only; the boss level, the clan and
  -- the gate are worked out by a queued task, for every switched-on boss, because the faction is not known before the first wave.
  local function onInit(args)
    local inc = contextObject(args)
    if not inc or not G.isInvaderIncident(inc) then return end
    if G.readNum(inc, "InvaderType") ~= 1 then
      local vkey = G.incidentKey(inc)   -- a visitor (the negotiator): its key only, the rest is queued (negotiator.lua)
      if vkey then X.negotiator.visitorSeen(vkey, "init") end
      return
    end
    local key = G.incidentKey(inc)
    if not key then once("noaddr-init", "raid announced but it has no address to be tracked by"); return end
    local ids = B.bossIds()
    if X.prep.bossesChecked and #ids == 0 and not B.alphasOn() then
      -- no boss is switched on: nothing could ever be eligible. The plain raid still rolls on the world's own enhanced values, and
      -- only the world's sync puts them into cfg (it asks the game which world runs): queued, outside this frame
      G.later(B.DEFER_MS, B.syncWorld)
      return
    end
    local rec = tracker:early(key, { now = X.now() })
    X.stats.inits = X.stats.inits + 1
    X.log("a raid is announced (OnInitialized): its boss level, clan and gate are prepared now, the faction is not known yet")
    B.prepareRaid(key, rec, ids)
  end

  -- A raid that can take no boss (a raid of Pals, a faction with no boss) still counts for its clan: one step up, once, at its
  -- first wave fire (B.count is pure and counts a record once). The clan was read by the task queued at OnInitialized; when that
  -- hook did not fire there is no record and no clan, and the shared "unknown clan" counter takes the step (the log says so).
  local function countPlain(key, why)
    if X.prep.bossesChecked and not B.anyBoss() then return end   -- no boss is switched on: there is no chance to raise
    local rec = tracker:get(key) or tracker:early(key, { now = X.now() })
    B.count(rec, why)
  end

  -- What kind of fire this is, from the incident itself, in the frame's own reads (no new read): returns nil when the fire is not a wave
  -- start of a raid this mod handles (a negotiator visit, a second fire inside one wave, no address, an unknown or non-human group, no
  -- boss switched on for it; each logs its own line once), else its plain values: key, row (the
  -- game's own row, even when the title is ours), ours (the row is our title row), group, faction (nil for a raid of Pals), alphaRaid,
  -- random (any switched-on boss may come: the roll chooses) and bossId (the faction's boss, nil in random mode and for an alpha).
  -- A raid that can take no boss (a raid of Pals with no alphas, a faction with no boss, no boss switched on) is returned too, as
  -- { plain = true, why = <how it is counted>, key, row, ours, group }: it still counts for its clan and can still be an enhanced raid
  -- (onWave). Only what is not a raid wave start at all (a visit, no address, a second fire, no group) returns nil.
  local function classify(inc)
    if G.readNum(inc, "InvaderType") ~= 1 then
      X.stats.visits = X.stats.visits + 1
      local vkey = G.incidentKey(inc)
      if vkey then X.negotiator.visitorSeen(vkey, "wave") end
      return nil
    end
    local key = G.incidentKey(inc)
    if not key then once("noaddr", "wave ignored: the raid has no address to be tracked by"); return end
    local spawned = G.readNum(inc, "SpawnedCount")
    if spawned == nil then
      once("nospawned", "SpawnedCount is not readable: a second fire inside one wave cannot be told from a wave start")
    elseif spawned ~= 0 then
      X.stats.dupFires = X.stats.dupFires + 1
      once("spawned-" .. key, "wave fire ignored: SpawnedCount is " .. X.text.fmt(spawned) .. ", members are already spawning (not a wave start)")
      return nil
    end
    local row = G.readStr(inc, "ChosenInvaderDataRowName")
    local prior = tracker:get(key)
    -- our own title (B.retitle): the raid is still the one the game drew. Seen live 2026-12-06: after that write the game's handle
    -- list was empty at wave 2, which reads as a new raid; a new raid gets a row the game chose, never ours, so it is not one.
    local ours = prior ~= nil and prior.titleRow ~= nil and row == prior.titleRow and prior.row ~= nil
    if ours then row = prior.row end
    local group, why = G.rowGroup(row)
    if not group then once("nogroup-" .. key, "wave ignored: " .. tostring(why)); return end
    local faction, notHuman = R.parseGroup(group)
    local forced = X.dev and X.dev.forced(prior)   -- dev `raid <base> <clan>`: claimed at the raid's start, kept by its record
    -- A raid of Pals (config.alphas, at least one alpha kept): it rolls like a human raid, for an alpha instead of a tower boss.
    -- Without alphas it is only counted, as before.
    local alphaRaid = false
    if not faction and not forced then
      if notHuman == "monster" and B.alphasOn() then
        alphaRaid = true
      else
        once("notnpc-" .. key, "raid ignored: " .. group .. " is not a human faction group")
        return { plain = true, why = "a raid of Pals", key = key, row = row, ours = ours, group = group }
      end
    end
    -- bossChoice "faction": the raid's own faction decides the boss. "random": every human-faction raid may take any switched-on
    -- boss (chosen at the roll, B.decide), so the boss is not known until then.
    local random = forced or (not alphaRaid and cfg.bossChoice == "random")
    local bossId = (not random and not alphaRaid) and X.prep.bosses[faction] or nil
    if alphaRaid then
      -- the boss is an alpha, drawn at the roll (B.decide): bossChoice and the tower bosses do not matter here
    elseif random then
      if #B.bossIds() == 0 then
        once("noboss-" .. key, "raid ignored: no boss is switched on" .. (X.prep.bossesChecked and "" or " (boss ids not checked yet)"))
        return { plain = true, why = "no boss is switched on", key = key, row = row, ours = ours, group = group }
      end
    elseif not bossId then
      once("noboss-" .. key, "raid ignored: no boss for faction " .. faction .. (X.prep.bossesChecked and "" or " (boss ids not checked yet)"))
      return { plain = true, why = "no boss for its faction", key = key, row = row, ours = ours, group = group }
    end
    return { key = key, row = row, ours = ours, group = group, faction = faction, alphaRaid = alphaRaid, random = random, bossId = bossId }
  end

  -- Wave start of a raid: the Blueprint function runs after the member count is read and before the first
  -- member is spawned, once per wave, for a raid and for a negotiator visit.
  -- A raid is found by its key (address + the incident's own object name). Two signs say a fire is not what it
  -- seems: SpawnedCount above 0 (members already spawn: a second fire inside one wave, never counted) and an empty
  -- IndividualHandleList (the first wave of a raid: the real log shows 0 there and a positive number at every
  -- later wave, so a record found under this key is an older raid and is dropped).
  -- Here the faction is known, so the raid's eligibility and its chance roll are decided from the plain values prepared outside
  -- the frame (B.decide reads no game object). Nothing is worked out here that needs the game: what is missing at the raid's
  -- last wave means no boss.
  local function onWave(args)
    local inc = contextObject(args)
    if not inc or not G.isInvaderIncident(inc) then return end
    local c = classify(inc)
    if not c then return end
    if c.plain then
      -- a raid that takes no boss: counted for its clan as before; when enhancedChance is above 0 its wave is also counted by the
      -- tracker (it has a wave number) and it takes its own roll for the enhanced raid, like every raid (B.grow)
      if (cfg.enhancedChance or 0) <= 0 then countPlain(c.key, c.why); return end
      local total = X.prep.waves and X.prep.waves[c.group] or nil
      local rec = tracker:step(c.key, { row = c.row, now = X.now(), resetAfter = cfg.raidIdleResetSeconds, total = total,
        fresh = (G.handleCount(inc) == 0) and not c.ours })
      countPlain(c.key, c.why)
      B.grow(inc, rec)
      return
    end
    local key, row, ours, group, faction = c.key, c.row, c.ours, c.group, c.faction
    local alphaRaid, random, bossId = c.alphaRaid, c.random, c.bossId
    local total = X.prep.waves and X.prep.waves[group] or nil
    if not total then once("nototal-" .. group, "waves of " .. group .. " unknown (raid table not read): no boss for it") end
    local handles = G.handleCount(inc)
    if handles == nil then once("nohandles", "IndividualHandleList is not readable: a new raid on a reused key is told only by its object name") end
    if ours and handles == 0 then X.log("wave: the raid's handle list is empty but its row is our title row: the same raid goes on") end
    local rec, restart = tracker:step(key, { row = row, now = X.now(), resetAfter = cfg.raidIdleResetSeconds, total = total,
      fresh = (handles == 0) and not ours })
    rec.faction = faction
    rec.wantBoss = alphaRaid and "alpha" or (random and "random" or bossId)
    if alphaRaid then
      rec.alphaRaid = true
      rec.alphaRegion = R.monsterRegion(group)
      -- "3 to 4 waves, not 5": a 5-wave group's last alpha wave is wave 4; the roll draws each alpha's wave up to it (R.alphaPlan)
      if rec.alphaLast == nil then rec.alphaLast = R.alphaWave(total) end
      if rec.bossWave == nil then rec.bossWave = rec.alphaLast end
    end
    X.stats.waves = X.stats.waves + 1
    if restart then X.log("an older record under this raid's key was dropped (" .. restart .. "): this is a new raid, the count starts again") end
    local at = R.bossWaveOf(rec)   -- the wave that takes the boss: the last, or the first planned alpha wave
    local isLast = at ~= nil and rec.wave == at
    local mark = ""
    if total and rec.wave == total then mark = ", LAST WAVE"
    elseif isLast then mark = (rec.alphaRaid and ", ALPHA WAVE" or ", BOSS WAVE") .. " (the group has " .. total .. ")" end
    X.log(string.format("wave %d/%s of %s (%s)%s%s", rec.wave, total and tostring(total) or "?", group, faction or "Pals", mark,
      (rec.wave == 1 and rec.fromInit) and ", prepared at the raid's start" or ""))
    -- an alpha raid decides by its own wave at the latest: a roll after it could say boss with no wave left to place it
    -- the wave's average level goes on the record before the roll: the alphas' count (R.alphaCountFor) reads it when the roll hits
    if alphaRaid and cfg.raidGrowth then B.readWave(inc, rec) end
    if X.dev then X.dev.decide(rec, group) end   -- dev: a forced raid takes no roll, the clan's boss
    if not rec.decided and (not rec.bossWave or rec.wave <= R.lastBossWave(rec)) then B.decide(rec, bossId) end   -- pure: plain values prepared outside this frame
    at = R.bossWaveOf(rec)
    isLast = at ~= nil and rec.wave == at
    if alphaRaid and rec.alphaPick then bossId = rec.alphaPick.id end
    -- the enhanced raid (config.enhancedChance, raidSize, raidGrowth): the wave grows once the boss roll is known, so the turn, the
    -- boss and the goons' raise all see it
    B.grow(inc, rec)
    if random and rec.chosenBoss then
      bossId = rec.chosenBoss
      -- from the wave of the choice on, the whole raid is the boss's clan (before the boss is written into slot 1)
      if rec.decided == "hit" and total and rec.wave <= total and not rec.bossWritten then B.turnRaid(inc, rec, group) end
    end
    if R.takeBossTurn(rec) then
      local ok
      if alphaRaid then ok = B.place(inc, rec, nil, group, key, B.alphasForWave(rec, (G.memberCount(inc))))
      else ok = B.place(inc, rec, bossId, group, key) end
      if not ok then X.log("boss raid goes on without its boss") end
    else
      if isLast and not rec.decided then
        X.log("no boss: the raid reached its last wave with no eligibility answer or none eligible, it stays a normal one")
        B.count(rec, "no answer by its last wave")
      end
      if (not rec.decided or rec.decided == "hit") and at and rec.wave < R.lastBossWave(rec) then
        local ids = { bossId }
        if alphaRaid then ids = {} end   -- no tower gate for a raid of Pals: the alpha gate is read on its own
        if random then ids = B.bossIds() end   -- the boss is not known yet: the gate answers for every one
        B.prepareRaid(key, rec, ids)   -- the fallback when OnInitialized did not fire, and the refresh of the level
      end
    end
  end

  -- Every dead raider's body goes after cfg.bodySeconds (0: the bodies stay), from a queued task: the death frame still reads its
  -- damage. Over its last G.FADE_SECONDS the game's own fade lowers its opacity for every player, and its life span is cut to
  -- end with the fade; the first life span stays when the fade cannot be sent, so the body still goes at its time. The fade
  -- task holds the body up to bodySeconds: it acts only on the same object (address and name, as onDead counts a death), never
  -- on another that took a freed address.
  local function removeBody(actor, key)
    if cfg.bodySeconds <= 0 then return end
    local seconds = cfg.bodySeconds
    local fade = math.min(G.FADE_SECONDS, seconds)
    local id = G.incidentKey(actor)
    G.later(B.DEFER_MS, function()
      if not G.removeBodyAfter(actor, seconds) then
        once("nobody-" .. key, "raid bodies: a body could not be given its life span, it stays")
        return
      end
      once("body-" .. key, "raid bodies: each dead raider of this raid goes " .. seconds .. " s after its death, fading out over its last " .. fade .. " s")
      G.later((seconds - fade) * 1000, function()
        if not G.valid(actor) or G.incidentKey(actor) ~= id then return end
        if G.fadeOut(actor) and G.removeBodyAfter(actor, fade) then return end
        once("nofade-" .. key, "raid bodies: a body could not fade out, it goes at its time without the fade")
      end)
    end)
  end

  -- A raider died. When it is the boss of a tracked raid and its loot was not given yet, the record is closed and the
  -- loot is queued for the game thread: the grant never runs inside the death processing.
  local function onDead(args)
    local inc = contextObject(args)
    if not inc or not G.isInvaderIncident(inc) then return end
    local key = G.incidentKey(inc)
    if not key then return end
    local okd, di = pcall(function() return args[2]:get() end)
    if not okd or di == nil then once("nodead-" .. key, "death ignored: the death info is not readable"); return end
    local actor = G.readObj(di, "SelfActor")
    if not actor then return end
    removeBody(actor, key)
    local rec = tracker:get(key)
    if not rec or not rec.bossWritten then return end
    local id = G.characterId(actor)
    if not id then return end
    -- one of the raid's bosses still alive with this id (a raid of Pals may bring several alphas); a death counted once per actor
    -- (its address and object name, as a raid is keyed)
    local addr = G.incidentKey(actor)
    rec.deadActors = rec.deadActors or {}
    if addr and rec.deadActors[addr] then return end
    local entry
    for _, e in ipairs(rec.bosses or {}) do
      if not e.dead and e.id:lower() == id:lower() then entry = e; break end
    end
    if not entry then return end
    entry.dead = true
    if addr then rec.deadActors[addr] = true end
    rec.lootGiven = true
    X.log("the " .. (entry.alpha and "alpha" or "boss") .. " died (level " .. tostring(rec.bossLevel) .. ")")
    -- the raid is over for this mod once no wave of it is left and none of its bosses lives: then the same key can never carry
    -- its count into another raid. A wave still to come (wave 5 of a 5-wave raid whose alpha came at wave 4) or a boss still
    -- alive keeps the record, so it is not taken for a new raid that counts and rolls again (review of 2026-12-05).
    local alive = false
    for _, e in ipairs(rec.bosses) do if not e.dead then alive = true end end
    local last = rec.total
    if (not last or rec.wave >= last) and not alive then tracker:drop(key) end
    if not G.later(B.DEFER_MS, function() B.grantLoot(rec, G.actorPos(actor), entry) end) then X.log("loot NOT granted: the game-thread timer could not be set") end
  end

  -- A raider was hit (config.fightBack): the frame names the controller and queues the work (src/fight.lua); it reads nothing else.
  local function onHit(args)
    if not cfg.fightBack then return end   -- a world that turned it off (the hook stays set for the game's life)
    local comp = contextObject(args)
    if comp then X.fight.onHit(comp) end
  end

  H.DEFS = {
    { name = "init", path = BASE .. ":OnInitialized", fn = onInit },
    { name = "wave", path = BASE .. ":DummyActorSetLoaction", fn = onWave },
    { name = "dead", path = ENEMY .. ":OnDeadEnemy", fn = onDead },
  }
  local HIT_DEF = { name = "hit", path = HIT .. ":OnEachDamage", fn = onHit }
  if cfg.fightBack then   -- false: the game's own behaviour, the hook is not even set
    H.DEFS[#H.DEFS + 1] = HIT_DEF
  end

  -- ---------------------------------------------------------------- registration

  local function callbackFor(def)
    return function(...)
      local args = table.pack(...)
      local ok, err = pcall(def.fn, args)
      if not ok then pcall(X.log, "hook " .. def.name .. " callback error: " .. tostring(err)) end
    end
  end

  local function tryRegister(e)
    local def = e.def
    local f = G.find(def.path)
    if not f then
      if not e.noted then
        e.noted = true
        X.log("hook " .. def.name .. " pending: the function is not loaded yet (retrying)")
      end
      return
    end
    local okf, flags = pcall(function() return f:GetFunctionFlags() end)
    if not okf or type(flags) ~= "number" then
      e.status = "failed"
      X.log("hook " .. def.name .. " NOT registered: the function flags cannot be read, so a native function cannot be ruled out")
      return
    end
    if (flags & FUNC_NATIVE) ~= 0 then
      e.status = "failed"
      X.log("hook " .. def.name .. " NOT registered: the game says this function is native, and no native function is hooked")
      return
    end
    local ok, a, b = pcall(RegisterHook, def.path, callbackFor(def))
    if ok then
      e.status = "registered"
      X.log(string.format("hook %s registered (script, flags 0x%X)", def.name, flags))
    else
      e.errors = e.errors + 1
      if e.errors >= 3 then
        e.status = "failed"
        X.log("hook " .. def.name .. " FAILED for good: " .. tostring(a))
      elseif e.errors == 1 then
        X.log("hook " .. def.name .. " register error (will retry): " .. tostring(a))
      end
    end
  end

  -- Must run on the game thread; main starts it from the first timer tick, never at load. Returns H.tick(): true when nothing is left to do.
  function H.start()
    if started then return end
    started = true
    for _, def in ipairs(H.DEFS) do entries[#entries + 1] = { def = def, status = "pending", errors = 0 } end
    return H.tick()
  end

  -- A world's own settings turned fightBack on while config.lua has it off: the hook is set now, from the raid's preparation
  -- (a queued task on the game thread, never a hook frame). Once is enough: onHit reads cfg.fightBack at each hit.
  function H.wantHit()
    for _, d in ipairs(H.DEFS) do if d == HIT_DEF then return end end
    H.DEFS[#H.DEFS + 1] = HIT_DEF
    if not started then return end   -- H.start takes it with the others
    local e = { def = HIT_DEF, status = "pending", errors = 0 }
    entries[#entries + 1] = e
    local ok, err = pcall(tryRegister, e)
    if not ok then pcall(X.log, "hook hit register crashed: " .. tostring(err)) end
  end

  function H.pendingCount()
    local n = 0
    for _, e in ipairs(entries) do if e.status == "pending" then n = n + 1 end end
    return n
  end

  -- Try what is still pending. Returns true when nothing is left to retry.
  function H.tick()
    for _, e in ipairs(entries) do
      if e.status == "pending" then
        local ok, err = pcall(tryRegister, e)
        if not ok then pcall(X.log, "hook " .. e.def.name .. " register crashed: " .. tostring(err)) end
      end
    end
    local ok, done = pcall(H.prepare)
    if not ok then pcall(X.log, "start-up check crashed: " .. tostring(done)); done = false end
    return H.pendingCount() == 0 and done == true
  end

  -- The retry chain: one-shot timers, none of them a command poll. Stops when everything is registered and
  -- checked, or gives up after GIVE_UP tries.
  local function chain()
    tries = tries + 1
    local done = H.tick()
    if done then
      X.log("start-up finished: hooks registered, tables checked")
      return
    end
    if tries >= GIVE_UP then
      X.log("start-up gave up after " .. tries .. " tries: see the lines above for what is missing")
      return
    end
    G.later(tries < SLOW_AFTER and 5000 or SLOW_MS, chain)
  end

  function H.begin()
    G.later(1000, function()
      if H.start() then
        X.log("start-up finished: hooks registered, tables checked")
      else
        G.later(5000, chain)
      end
    end)
  end

  function H.status()
    local out = {}
    for _, e in ipairs(entries) do out[#out + 1] = { name = e.def.name, status = e.status, path = e.def.path } end
    return out
  end

  H.onInit, H.onWave, H.onDead, H.onHit = onInit, onWave, onDead, onHit
  X.hooks = H
  return H
end
