-- Reprisal: what the mod does to a raid and after it. Loaded as `return function(X) ... end`.
-- computeLevel (the boss level rule on live data), place (rewrite the boss wave), grantLoot (the boss died).
-- No player name, id or address goes into a log line: players are counted, never named.
return function(X)
  local R, G = X.rules, X.game
  local cfg = X.cfg
  local B = {}

  -- Work that must not run inside a hook frame is queued with this delay (the probe's own ExecuteInGameThread-
  -- WithDelay(0, ...) call) and runs on the game thread after the hook returned.
  B.DEFER_MS = 0
  B.RETRY_MS = 3000
  B.WAVE_RETRY_MS, B.WAVE_TRIES = 2000, 30   -- the wave count waits for the game's first wave: every 2 s, 60 s at most
  B.WAVE_CHECK_MS = 5000                      -- then it is read again, in case the game sets its own count once more
  B.FORCE_SECONDS = 900   -- a forced raid (dev `raid <base> <clan>`) waits this long for its raid, then is dropped
  B.FOLLOW_MS = 15000

  -- Plain copies for the raid record: numbers only, never a game object.
  local function copyGid(g) return g and { A = g.A, B = g.B, C = g.C, D = g.D } or nil end
  local function copyPos(p) return p and { x = p.x, y = p.y, z = p.z } or nil end

  -- ---------------------------------------------------------------- the beaten-boss gate

  -- Read the clan and the tower flags once, and answer for each boss id of `bossIds`: "yes", "no" or "unreadable".
  -- Everything here reads game objects (the base's clan, every connected player's clan and record): it runs from a queued
  -- task or a developer verb, never inside a hook frame. Returns a plain table: byBoss[id] = { answer, counts }, group (a
  -- plain guid copy or nil), online, connected, notes (one line per failing step, with how many players it hit), keys (the
  -- tower names seen in the flags of the online clan members: no player is named by them), paths used.
  function B.evaluateGate(base, bossIds)
    local d = { byBoss = {}, notes = {}, keys = {}, connected = 0, online = 0, clanRead = 0, flagsRead = 0 }
    local why = {}
    local function bump(text) why[text] = (why[text] or 0) + 1 end
    local group, gwhy = G.baseGroup(base.model)
    if group then d.group = copyGid(group) else d.groupWhy = tostring(gwhy); d.notes[#d.notes + 1] = tostring(gwhy) end
    local all = G.connected()   -- the player states: a member with no live character is still online
    d.connected = #all
    local seen, seenList = {}, {}
    local alphaSeen = {}
    d.alphaKeys = {}        -- the spawner names set true for the online members, as the game gives them (developer verb `beaten`)
    d.alphaKeySet = {}      -- the same, normalised (R.normKey): what an alpha's spawner is looked up in
    d.alphaUnreadable = not group   -- a step of the alpha read failed (no clan, a record or an entry that cannot be read): "no" is then not safe
    local people = {}
    for _, e in ipairs(all) do
      local p = {}
      if group then
        local clan, cwhy = G.playerClan(e.state, group)
        p.clan = clan
        if clan then d.clanRead = d.clanRead + 1 else bump(cwhy); d.alphaUnreadable = true end
      end
      if p.clan == "member" then
        d.online = d.online + 1
        local flags, fwhy = G.towerFlags(e.state)
        if flags then
          d.flagsRead = d.flagsRead + 1
          p.flags = flags
          p.unreadable = type(fwhy) == "table" and fwhy.unreadable or 0   -- entries of the flag whose Key or Value could not be read
          for _, f in ipairs(flags) do
            local k = R.normKey(f.key)
            if not seen[k] then seen[k] = true; seenList[#seenList + 1] = f.key end
          end
        else
          bump(fwhy)
        end
        -- the field alphas this member has defeated (developer verb `beaten` only: the keys are not known yet)
        local alphas, ainfo = G.defeatFlags(e.state, "NormalBossDefeatFlag")
        if alphas then
          d.alphaRead = (d.alphaRead or 0) + 1
          if type(ainfo) == "table" and (ainfo.unreadable or 0) > 0 then d.alphaUnreadable = true end
          for _, f in ipairs(alphas) do
            if f.value then
              d.alphaKeySet[R.normKey(f.key)] = true
              if not alphaSeen[f.key] then alphaSeen[f.key] = true; d.alphaKeys[#d.alphaKeys + 1] = f.key end
            end
          end
        else
          d.alphaUnreadable = true
        end
      end
      people[#people + 1] = p
    end
    table.sort(seenList)
    d.keys = seenList
    table.sort(d.alphaKeys)
    local reasons = {}
    for text in pairs(why) do reasons[#reasons + 1] = text end
    table.sort(reasons)
    for _, text in ipairs(reasons) do d.notes[#d.notes + 1] = text .. " (" .. why[text] .. " player(s))" end
    local all_ = R.allTowerKeys(cfg)
    for _, id in ipairs(bossIds) do
      local want = R.wantedKeys(cfg, id)
      local entries = {}
      local unrecognised, unreadableEntries = 0, 0
      for _, p in ipairs(people) do
        local e = { clan = p.clan }
        if p.clan == "member" and p.flags then
          local beaten, bwhy, kind = R.beatenFrom(p.flags, want, all_, p.unreadable)
          e.beaten = beaten
          if beaten == nil then
            if kind == "unreadable" then unreadableEntries = unreadableEntries + 1 else unrecognised = unrecognised + 1 end
          end
        end
        entries[#entries + 1] = e
      end
      local answer, counts = R.gateDecide(entries, group ~= nil)
      d.byBoss[id] = { answer = answer, counts = counts, unrecognised = unrecognised, unreadableEntries = unreadableEntries }
    end
    return d
  end

  -- One line for the alpha gate of a raid: how many players were read and how many alpha spawners they have beaten (the names stay
  -- out of the log; the developer verb `beaten` lists them).
  function B.alphaGateText(d)
    return string.format("online clan members=%d of %d connected, alpha flags read for %d, %d spawner(s) beaten%s", d.online, d.connected,
      d.alphaRead or 0, #d.alphaKeys, d.alphaUnreadable and " | a step of the read failed (a spawner not beaten is then unreadable, not \"no\")" or "")
  end

  function B.gateText(d, id)
    local g = d.byBoss[id]
    return string.format("%s: online clan members=%d of %d connected (beaten %d, not beaten %d, unreadable %d) clan read for %d, flags read for %d%s%s%s",
      g.answer, g.counts.online, d.connected, g.counts.yes, g.counts.no, g.counts.unknown, d.clanRead, d.flagsRead,
      g.unrecognised > 0 and (", " .. g.unrecognised .. " flag(s) keyed in a way the mod does not recognise") or "",
      g.unreadableEntries > 0 and (", " .. g.unreadableEntries .. " flag(s) with an entry whose key or value could not be read") or "",
      #d.notes > 0 and (" | " .. table.concat(d.notes, "; ")) or "")
  end

  -- ---------------------------------------------------------------- eligibility and the rising chance

  -- Is this raid eligible for its boss? Plain values only, no game call: the record holds the level (rec.pre), the gate's
  -- answers (rec.gates) and the clan. Eligible means: the boss level, AFTER the clamp, reaches the boss's own minimum
  -- (config.minBossLevel), and the beaten-boss gate says yes (or is unreadable with gateUnreadable "boss", or is off).
  -- Returns "yes", "no" (why) or "pending" (why: the answer is not there yet), and a third value, the same reason in a few words
  -- (the one line of the random mode lists it for each boss).
  function B.eligibility(rec, bossId)
    if not rec.pre then return "pending", "the boss level is not prepared yet", "no level yet" end
    local min = cfg.minBossLevel[bossId] or 0
    if rec.pre.level < min then
      return "no", string.format("boss level %d is below the minimum %d of %s", rec.pre.level, min, bossId),
        string.format("level %d < %d", rec.pre.level, min)
    end
    if not cfg.requireBeaten then return "yes" end
    local g = rec.gates[bossId]
    if not g then return "pending", "the gate has no answer yet", "no gate answer yet" end
    if g.answer == "yes" then return "yes" end
    if g.answer == "no" then return "no", "no online member of the raided clan has beaten " .. bossId, "tower not beaten" end
    if cfg.gateUnreadable == "boss" then return "yes", "gate unreadable, config.gateUnreadable is \"boss\"" end
    return "no", "gate unreadable and config.gateUnreadable is \"no boss\"", "gate unreadable"
  end

  -- ALPHAS: can a raid of Pals bring one? The start-up check keeps no alpha at all when config.alphas is false (nothing is even read
  -- then), when alphas.lua is not loaded, or when none of its ids is a row of the game's table.
  function B.alphasOn()
    return X.prep.alphas ~= nil and #X.prep.alphas > 0
  end

  -- Is any kind of boss possible at all? (the chance only counts when one could come)
  function B.anyBoss()
    return #B.bossIds() > 0 or B.alphasOn()
  end

  -- The alphas a raid of Pals can bring, from plain values only (rec.pre, rec.alphaGate): the same shape of answer as B.randomEligibility:
  -- "yes", a note and the list; "no" and one line that says why; or "pending" and the line.
  function B.alphaEligibility(rec)
    local level = rec.pre and rec.pre.level
    -- bossChoice "faction" (the default): only an alpha of the raid's own region; "random": any region
    local region = cfg.bossChoice ~= "random" and (rec.alphaRegion or "?") or nil
    local state, list, c, guessed = R.alphaEligible(X.prep.alphas, level, cfg.requireBeaten, rec.alphaGate, cfg.gateUnreadable, region)
    if state == "pending" then
      return "pending", level and "the alpha gate has no answer yet" or "the boss level is not prepared yet"
    elseif state == "no" then
      return "no", string.format("no alpha qualifies (boss level %s: %d above it, %d spawner(s) not beaten, %d gate unreadable%s)",
        tostring(level), c.above, c.notBeaten, c.unreadable,
        (region and c.otherRegion > 0) and string.format(", %d of another region than %s", c.otherRegion, region) or "")
    end
    return "yes", string.format("%d of %d alpha(s) qualify at boss level %d%s%s", #list, #X.prep.alphas, level,
      (region and c.otherRegion > 0) and (" in region " .. region) or "",
      guessed and ", the gate being unreadable and config.gateUnreadable \"boss\"" or ""), list
  end

  -- The draw of an alpha raid: one of the eligible alphas, uniformly, by X.rng(); kept in the record.
  function B.chooseAlpha(rec, eligible)
    local pick = eligible[1]
    if #eligible > 1 then pick = eligible[R.pickIndex(X.rng(), #eligible)] end
    rec.alphaPick = pick
    X.log(string.format("alpha chosen: %s (%s, map level %d, spawner %s) among %d, it comes at wave %s", pick.id, pick.name, pick.level,
      pick.spawner, #eligible, tostring(rec.bossWave or rec.total or "?")))
    return pick
  end

  -- RANDOM MODE (config.bossChoice): the eligible bosses of a raid are every switched-on boss for which B.eligibility says yes.
  -- Returns "yes", a note (or nil) and the list of eligible { id, faction }; or "no" and one line that says why each boss does not
  -- qualify; or "pending" and the line when no boss is eligible yet and an answer is still missing. Plain values only.
  function B.randomEligibility(rec)
    local list = B.bossList()
    local yes, notes, parts, waiting = {}, {}, {}, 0
    local firstWhy
    for _, b in ipairs(list) do
      local state, why, short = B.eligibility(rec, b.id)
      if state == "yes" then
        yes[#yes + 1] = b
        if why then notes[#notes + 1] = b.id .. ": " .. why end
      else
        if state == "pending" then waiting = waiting + 1; firstWhy = firstWhy or why end
        parts[#parts + 1] = b.id .. ": " .. tostring(short)
      end
    end
    if #yes > 0 then return "yes", #notes > 0 and table.concat(notes, "; ") or nil, yes end
    if waiting == #list and firstWhy then return "pending", firstWhy end
    local line = "no boss qualifies (" .. table.concat(parts, "; ") .. ")"
    return waiting > 0 and "pending" or "no", line
  end

  -- The draw of the random mode: one of the eligible bosses, uniformly, by X.rng(). Kept in the record (the boss and its
  -- faction); the raid turns to that faction from the next wave seam on.
  function B.chooseBoss(rec, eligible)
    local pick = eligible[1]
    if #eligible > 1 then pick = eligible[R.pickIndex(X.rng(), #eligible)] end
    rec.chosenBoss = pick.id
    rec.bossFaction = pick.faction
    local ids = {}
    for _, b in ipairs(eligible) do ids[#ids + 1] = b.id end
    X.log(string.format("boss chosen at random: %s (%s) among %d: %s", pick.id, pick.faction, #eligible, table.concat(ids, ", ")))
    return pick
  end

  -- EVERY raid counts (PK, 2026-12-03: "each raid increase it by 5%"): a raid raises its clan's chance one step, ONCE, whatever
  -- it is: a raid of Pals, a faction with no boss, a raid that is not eligible, a roll that missed, a roll that hit. It is the
  -- only place a counter goes up. The step is raised AT ONCE, so a raid that ends early or dies in a server restart has already
  -- counted; a placed boss puts the clan back to the first step (B.settle). Pure on plain values: the clan was read outside the
  -- frame, the counters are in memory, the file is written later from a timer. `why` makes the log line of a raid that takes
  -- no roll (the roll writes its own). Returns the step the clan stood at BEFORE this raid: the chance this raid rolls at.
  function B.count(rec, why)
    if rec.counted then return rec.stepAt end
    local clan = rec.clan
    if not clan then
      clan = R.UNKNOWN_CLAN
      X.log("the raided clan cannot be read (" .. tostring(rec.clanWhy or "no clan was read") .. "): the shared \"unknown clan\" counter is used")
    end
    rec.clanUsed = clan
    rec.stepAt = X.chance.step(clan)
    rec.raisedTo = X.chance.advance(clan)
    rec.counted = true
    if why then
      local from, to = X.chance.percent(rec.stepAt), X.chance.percent(rec.raisedTo)
      X.log(string.format("raid counted (%s): the clan's chance %s (step %d)", why,
        to == from and ("stays at " .. to) or ("rises from " .. from .. " to " .. to), rec.raisedTo))
    end
    return rec.stepAt
  end

  -- The chance roll, ONCE per raid, from the moment the raid is known to be eligible and before its last wave is written.
  -- Only an eligible raid rolls, at the chance its clan had before this raid counted (B.count). A raid that is not eligible is
  -- counted and takes no roll; one whose answer is not there yet waits. A raid counted as not eligible that becomes eligible at
  -- a later wave (its level rose) still rolls at the chance it started with, and is not counted twice.
  -- Returns "hit", "miss", "no" or "pending".
  function B.decide(rec, bossId)
    if rec.decided then return rec.decided end
    local alpha = rec.alphaRaid == true   -- a raid of Pals: its boss is an alpha, drawn from the map's alphas
    local random = not alpha and cfg.bossChoice == "random"
    local state, why, eligible
    if alpha then state, why, eligible = B.alphaEligibility(rec)
    elseif random then state, why, eligible = B.randomEligibility(rec)
    else state, why = B.eligibility(rec, bossId) end
    if state ~= "yes" then
      local note = state .. "|" .. tostring(why)
      if rec.lastNote ~= note then
        rec.lastNote = note
        if state == "no" then X.log("raid not eligible: " .. why .. ": no roll")
        else X.log("eligibility not known yet: " .. why) end
      end
      if state == "no" then B.count(rec, "not eligible") end
      return state
    end
    if why then X.log("raid eligible: " .. why) end
    local step = B.count(rec)
    -- the roll made when this raid's negotiator stood, if it has one (B.preRoll): its hit stands in for the draw
    local pre = B.takePreRoll(rec)
    local chance, hit, draw
    if pre then
      step, chance, hit, draw = pre.step, pre.chance, pre.hit, pre.draw
    else
      chance = R.chanceAt(cfg, step)
      if chance >= 1 then hit = true elseif chance <= 0 then hit = false else draw = X.rng(); hit = draw < chance end
    end
    local pct = X.chance.percent(step)
    -- the number drawn, so a log can show the dice: a boss needs a draw BELOW the chance
    local drew = draw and string.format(" | drew %.3f, a boss needs less than %.3f", draw, chance) or " | no draw, the chance decides alone"
    local says = pre and "the roll made when the negotiator came says " or "the roll says "
    if hit then
      rec.decided = "hit"
      rec.bossRaid = true
      -- B.settle puts the clan back to the first step when the boss is placed
      X.log(string.format("boss chance: step %d, %s: %sboss, it comes at %s%s", step, pct, says,
        alpha and ("wave " .. tostring(rec.bossWave or rec.total or "?")) or "the last wave", drew))
      if alpha then B.chooseAlpha(rec, eligible) elseif random then B.chooseBoss(rec, eligible) end
    else
      rec.decided = "miss"
      local now = rec.raisedTo
      X.log(string.format("boss chance: step %d, %s: %s, the clan's chance rises to %s (step %d)%s", step, pct,
        pre and (says .. "no boss") or "no boss this time", X.chance.percent(now), now, drew))
    end
    return rec.decided
  end

  -- The end of an eligible raid whose roll said boss: the boss was placed (the clan's chance goes back to the start) or it was
  -- not (the step already raised when the raid counted stays, as for any raid without a boss: nothing more moves). Once per raid.
  -- A hit that never reaches this (the raid ends early, a restart) also ends one step up, because B.count raised it.
  function B.settle(rec, placed)
    if rec.settled or rec.decided ~= "hit" then return end
    rec.settled = true
    local clan = rec.clanUsed or R.UNKNOWN_CLAN
    if placed then
      X.chance.reset(clan)
      X.log("boss placed: the clan's chance goes back to " .. X.chance.percent(0))
    else
      local now = rec.raisedTo or 0
      X.log(string.format("the roll said boss but none was placed: the clan's chance was raised to %s (step %d)", X.chance.percent(now), now))
    end
  end

  -- Every switched-on boss id, sorted: the gate is asked for all of them when the faction is not known yet.
  function B.bossIds()
    local seen, list = {}, {}
    for _, id in pairs(X.prep.bosses or {}) do if not seen[id] then seen[id] = true; list[#list + 1] = id end end
    table.sort(list)
    return list
  end

  -- The same boss ids with the faction each one belongs to, sorted by id: { { id, faction } }. A boss id mapped from two
  -- factions answers for the first of them by name.
  function B.bossList()
    local byId, ids, out = {}, {}, {}
    for faction, id in pairs(X.prep.bosses or {}) do
      if byId[id] == nil or faction < byId[id] then byId[id] = faction end
    end
    for id in pairs(byId) do ids[#ids + 1] = id end
    table.sort(ids)
    for _, id in ipairs(ids) do out[#out + 1] = { id = id, faction = byId[id] } end
    return out
  end

  -- Everything about a raid that reads game objects, worked out OUTSIDE any hook frame from a queued task (delay 0), and kept
  -- as plain values in the raid's record: the boss level (rec.pre), the raided clan (rec.clan, a counter key made of numbers,
  -- never logged) and, with the gate on, the gate's answer for each boss id of `ids` (rec.gates). The raid is looked up again by
  -- its key. It runs from the OnInitialized hook (rec.wave 0, ids = every switched-on boss, the faction is not known yet: the
  -- game chooses the row later) and again from the wave frames as the fallback and as the refresh of the level. The gate is
  -- asked once per raid and boss. Once the faction is known and the raid is before its last wave, the roll follows (B.decide).
  -- At the start (wave 0) a failure is tried once more after B.RETRY_MS.
  function B.prepareRaid(key, rec, ids, attempt)
    attempt = attempt or 1
    local wave = rec.wave
    local when = wave == 0 and "its start" or ("wave " .. wave)
    G.later(attempt == 1 and B.DEFER_MS or B.RETRY_MS, function()
      local function fail(text)
        if wave == 0 and attempt == 1 then
          X.log("raid not prepared at its start: " .. text .. " (tried again in " .. (B.RETRY_MS // 1000) .. " s)")
          B.prepareRaid(key, rec, ids, 2)
        else
          X.log("raid not prepared at " .. when .. ": " .. text .. " (tried again at the next wave)")
        end
      end
      if not rec.synced then   -- once per raid, here, outside any frame: the world's own settings go into cfg
        rec.synced = true
        X.world.sync()
      end
      local inc = G.incidentByKey(key)
      if not inc then return fail("the raid is not found again") end
      local base = G.targetBase(inc, G.bases())
      if not base then return fail("the raided base could not be found") end
      if wave == 0 and X.devForce then B.claimForce(rec, base) end
      local level, d = B.computeLevel(base)
      if level and rec.pre and rec.pre.level > level then
        -- the players who stood in the base earlier still count: a reading taken while they fight outside never lowers the boss
        X.log(string.format("boss level kept at %d (prepared at %s): the reading at %s gives %d: %s", rec.pre.level,
          rec.pre.wave == 0 and "the raid's start" or ("wave " .. rec.pre.wave), when, level, B.levelText(d)))
      elseif level then
        rec.pre = { level = level, wave = wave, text = B.levelText(d), notes = d.notes, gid = copyGid(base.gid), pos = copyPos(base.pos) }
        X.log("boss level prepared at " .. when .. ": " .. rec.pre.text)
      else
        X.log("level not prepared at " .. when .. ": " .. tostring(d.reason) .. " (tried again at the next wave)")
      end
      B.claimPreRoll(rec)
      local need = {}
      if cfg.requireBeaten and not rec.decided then
        for _, id in ipairs(ids) do if rec.gates[id] == nil then need[#need + 1] = id end end
      end
      local group, gwhy
      -- the alpha gate is read in the same pass as the tower gates: the raid's kind (humans or Pals) is not known at its start
      local needAlpha = B.alphasOn() and cfg.requireBeaten and not rec.decided and rec.alphaGate == nil
      if #need > 0 or needAlpha then
        local gd = B.evaluateGate(base, need)
        group, gwhy = gd.group, gd.groupWhy
        for _, id in ipairs(need) do
          local g = gd.byBoss[id]
          rec.gates[id] = { answer = g.answer, online = g.counts.online }
          X.log("gate for " .. id .. ": " .. B.gateText(gd, id))
        end
        if needAlpha then
          rec.alphaGate = { keys = gd.alphaKeySet, unreadable = gd.alphaUnreadable }
          X.log("alpha gate: " .. B.alphaGateText(gd))
        end
      elseif not rec.clan then
        local g, w = G.baseGroup(base.model)
        group, gwhy = g, w
      end
      if group then
        rec.group = copyGid(group)
        rec.clan = R.clanKey(rec.group)
        rec.clanWhy = nil
      elseif not rec.clan then
        rec.clanWhy = gwhy
      end
      local last = rec.bossWave or rec.total
      if rec.wantBoss and not rec.decided and last and rec.wave < last then B.decide(rec, rec.wantBoss) end
      if rec.decided == "hit" then B.afterHit(key, rec) end
    end)
  end

  -- The inputs of the level rule for one base, and the result. `detail` holds every input, for the logs and
  -- the developer verb `level`. Returns level (or nil), detail.
  function B.computeLevel(base)
    local d = { notes = {} }
    local near, all, info = {}, {}, {}
    if base.pos then
      near, all, info = G.playersNear(base.pos, cfg.playerRadiusCm)
    else
      d.notes[#d.notes + 1] = "the base position is not readable: no player can be placed in the base"
    end
    d.playersSeen = info.count or 0
    d.playerLevels = {}
    for _, e in ipairs(near) do
      if type(e.level) == "number" then d.playerLevels[#d.playerLevels + 1] = e.level end
    end
    d.playersInBase = #near
    d.baseLevel = base.level
    if type(base.level) ~= "number" then d.notes[#d.notes + 1] = "the base level is not readable: no percentage added" end

    -- The Pal sample: the Palbox and the party of each player in the base (not the Dimensional Pal Storage), pooled; the level rule keeps
    -- the strongest cfg.palShare percent. Reads at most R.PALBOX_SLOTS slots per player, here in the queued task. When no Pal of
    -- any player can be read, the 10 strongest worker Pals of the base are the sample, as before.
    local pool, pb, stepCount, stepOrder = {}, { party = 0, box = 0 }, {}, {}
    for _, e in ipairs(near) do
      local lv, pinfo = G.playerPals(e.state)
      for _, l in ipairs(lv) do pool[#pool + 1] = l end
      pb.party, pb.box = pb.party + pinfo.party, pb.box + pinfo.box
      if pinfo.capped then pb.capped = (pb.capped or 0) + 1 end
      for _, text in ipairs(pinfo.steps) do
        if not stepCount[text] then stepCount[text] = 0; stepOrder[#stepOrder + 1] = text end
        stepCount[text] = stepCount[text] + 1
      end
    end
    d.palbox = pb
    for _, text in ipairs(stepOrder) do d.notes[#d.notes + 1] = "palbox: " .. text .. " (" .. stepCount[text] .. " player(s))" end
    if pb.capped then d.notes[#d.notes + 1] = "palbox: " .. pb.capped .. " player(s) hold more than " .. R.PALBOX_SLOTS .. " slots: only the first " .. R.PALBOX_SLOTS .. " were read" end
    d.palTop = {}
    if #pool > 0 then
      d.source, d.palLevels, d.palShare = "palbox", pool, cfg.palShare
    else
      d.source, d.palShare = "workers", nil
      d.notes[#d.notes + 1] = "no Pal of any player's Palbox or party could be read: the " .. R.TOP_PALS .. " strongest worker Pals of the base are used"
      local levels, rinfo = G.roster(base.model)
      d.roster = rinfo
      if levels then
        d.palLevels = levels
      else
        d.palLevels = {}
        d.notes[#d.notes + 1] = "roster not read (" .. tostring(rinfo.why) .. "): the level uses the players alone"
      end
      if rinfo.failed and rinfo.failed > 0 then
        d.notes[#d.notes + 1] = rinfo.failed .. " worker slot(s) could not be read (" .. tostring(rinfo.why) .. ")"
      end
    end

    local cap, capWhy = G.levelCap()
    d.cap = cap
    local ceiling, ceilingFrom = R.ceiling(cfg, cap)
    d.ceiling, d.ceilingFrom = ceiling, ceilingFrom
    if not cap then d.notes[#d.notes + 1] = tostring(capWhy) end

    local level, detail = R.bossLevel({ players = d.playerLevels, pals = d.palLevels, palShare = d.palShare, baseLevel = base.level,
      minLevel = cfg.minLevel, maxLevel = ceiling })
    if not level then
      d.reason = detail
      return nil, d
    end
    d.level, d.average, d.percent, d.raw, d.clamped = level, detail.average, detail.percent, detail.raw, detail.clamped
    d.palTop = detail.palTop
    d.goonTarget = level - cfg.goonLevelOffset
    return level, d
  end

  -- up to 10 levels, "..." after them when there are more
  local function topText(list)
    local first = {}
    for i = 1, math.min(10, #list) do first[i] = list[i] end
    return table.concat(first, ",") .. (#list > 10 and ",..." or "")
  end

  function B.levelText(d)
    local top = d.palTop or {}
    local sample
    if d.source == "workers" then
      sample = string.format("palbox read=0 (party 0, box 0) workers read=%s top=%d (the %d strongest base workers): %s",
        d.roster and tostring(d.roster.read) or "?", #top, R.TOP_PALS, topText(top))
    else
      local pb = d.palbox or { party = 0, box = 0 }
      sample = string.format("palbox read=%d (party %d, box %d) top=%d (%s%%): %s", pb.party + pb.box, pb.party, pb.box, #top,
        X.text.fmt(d.palShare or cfg.palShare), topText(top))
    end
    return string.format("players in base=%d (levels %s) %s base level=%s average=%s percent=%s raw=%s min=%d ceiling=%s (%s)%s -> %s",
      d.playersInBase or 0, table.concat(d.playerLevels or {}, ","), sample, X.text.fmt(d.baseLevel),
      d.average and string.format("%.2f", d.average) or "n/a",
      X.text.fmt(d.percent), d.raw and string.format("%.2f", d.raw) or "n/a", cfg.minLevel, tostring(d.ceiling), tostring(d.ceilingFrom),
      d.clamped and (" clamped to " .. d.clamped) or "", tostring(d.level or d.reason))
  end

  -- RANDOM MODE: from the wave where the boss was chosen, the whole raid is the boss's clan ("you can't have goons from another boss
  -- clan"). At each wave seam, inside the wave hook, every member slot gets the CharacterID and the Otomo of the same slot taken
  -- from the boss faction's group in the raid table (read at start-up, X.prep.members): the same grade, the same wave (the
  -- target's last wave when it has fewer). Levels stay as the game set them. The array is never resized: the kinds are spread by
  -- Number, then cycled over the slots the incident already has. Same faction as the raid: nothing. Rows missing: one line, the
  -- members stay and the boss still comes. Returns true when members were rewritten.
  function B.turnRaid(inc, rec, group)
    local target = rec.bossFaction
    if not target or target == rec.faction then return false end
    local function skip(text)
      if not rec.turnSkipped then
        rec.turnSkipped = true
        X.log("raid NOT turned to " .. target .. ": " .. tostring(text) .. " (the members stay, the boss still comes)")
      end
      return false
    end
    local n, nwhy = G.memberCount(inc)
    if not n or n < 1 then return skip(n and "the member array is empty" or nwhy) end
    local _, grade = R.parseGroup(group)
    if type(grade) ~= "number" then grade = R.groupGrade(group) end   -- a raid of Pals has a grade too (a forced raid)
    if target ~= "Police" and not grade then
      grade = rec.turnGrade
      if not grade then
        local first = G.memberInfo(inc, 1)
        local picked, gwhy = R.pickGrade(X.prep.members, target, first and first.level, rec.wave)
        if not picked then return skip(gwhy) end
        grade = picked
        rec.turnGrade = picked
      end
    end
    local tgroup = R.targetGroup(target, grade)
    local plan, pwhy = R.turnPlan(X.prep.members, tgroup, rec.wave, n)
    if not plan then return skip(pwhy) end
    local done = 0
    for i, slot in ipairs(plan.slots) do
      if G.setMemberKind(inc, i, slot.id, slot.otomo) then done = done + 1 end
    end
    X.log(string.format("raid turned to %s: wave %d, %d members from %s wave %d%s", target, rec.wave, n, tgroup, plan.wave,
      done < n and (" (" .. (n - done) .. " not written)") or ""))
    if done > 0 and not rec.titleTried then
      rec.titleTried = true
      B.retitle(inc, rec, group, tgroup)
    end
    return done > 0
  end

  -- The raid's title follows its new clan: the banner "Raid - <group> -" is sent to each player once, after wave 1 has spawned,
  -- from the incident's chosen row, so the boss clan's wave-1 row is written there at wave 1. Only between groups of the same
  -- number of waves (the game's wave count may follow the row). The wave hook reads this row back as the one the game drew.
  function B.retitle(inc, rec, group, tgroup)
    local function kept(why) X.log("raid title kept as " .. tostring(group) .. ": " .. why) end
    if rec.wave ~= 1 then return kept("the banner was sent at wave 1, the boss came at wave " .. tostring(rec.wave)) end
    local row = X.prep.firstRows and X.prep.firstRows[tgroup]
    if not row then return kept("no wave-1 row of " .. tostring(tgroup) .. " in the raid table") end
    local mine, theirs = X.prep.waves and X.prep.waves[group], X.prep.waves and X.prep.waves[tgroup]
    local live = rec.forced and rec.waveTarget or mine   -- a forced raid's wave count is written to the clan's own
    if not live or live ~= theirs then
      return kept(string.format("%s has %s waves and %s has %s", tostring(group), tostring(mine or "?"), tgroup, tostring(theirs or "?")))
    end
    local was = rec.row
    if not G.setChosenRow(inc, row) then return kept("the row name could not be written") end
    rec.titleRow = row
    X.log(string.format("raid title turned to %s (row %s, was %s): the banner should name the boss's clan", tgroup, row, tostring(was)))
  end

  -- The last wave of a boss raid whose roll said boss, inside the hook that fires at the wave start: rewrite member 1 into the
  -- boss and raise the goons. `rec` is the raid's record (already marked placed). Never grows the array. The level comes from
  -- rec.pre (prepared outside any frame, refreshed at each wave before the last): nothing is worked out here, and a level
  -- that fell below the boss's minimum since the roll places no boss. Every way out settles the clan's counter once.
  function B.place(inc, rec, bossId, group, key)
    local pre = rec.pre
    if not pre then X.log("boss NOT placed: no boss level was prepared"); B.settle(rec, false); return false end
    local alpha = rec.alphaPick   -- an alpha raid: the alpha's own map level is its minimum
    local min = alpha and alpha.level or cfg.minBossLevel[bossId] or 0
    if pre.level < min then
      X.log(string.format("boss NOT placed: the boss level %d is below the minimum %d of %s, the raid stays a normal one", pre.level, min, bossId))
      B.settle(rec, false)
      return false
    end
    local n, why = G.memberCount(inc)
    if not n then X.log("boss NOT placed: " .. tostring(why)); B.settle(rec, false); return false end
    if n < 1 then X.log("boss NOT placed: the member array is empty"); B.settle(rec, false); return false end
    local level, gid, pos = pre.level, pre.gid, pre.pos
    for _, note in ipairs(pre.notes) do X.log("level note: " .. note) end
    X.log("boss level: " .. pre.text .. " (prepared at " .. (pre.wave == 0 and "the raid's start" or ("wave " .. pre.wave)) .. ", outside the spawn frame)")

    if alpha then
      X.log(string.format("alpha raid: %s (%s, map level %d, spawner %s) leads wave %d of %s%s", bossId, alpha.name, alpha.level, alpha.spawner,
        rec.wave, tostring(rec.total or "?"), (rec.total and rec.wave < rec.total) and ("; the group has " .. rec.total .. " waves, wave " .. (rec.wave + 1) .. " still comes") or ""))
    end
    local before = G.memberInfo(inc, 1)
    X.log(string.format("boss INTENT slot=1 of %d members: %s/L%s -> %s/L%d/no (about to write CharacterID, Level, Otomo)",
      n, before and before.id or "?", before and X.text.fmt(before.level) or "?", bossId, level))
    local ok, text = G.rewriteMember(inc, 1, bossId, level)
    X.log("boss write results: " .. text)
    local after = G.memberInfo(inc, 1)
    X.log(string.format("boss AFTER write: slot 1 is %s/L%s, the array still holds %s members", after and after.id or "?", after and X.text.fmt(after.level) or "?", tostring(G.memberCount(inc))))
    if not ok then B.settle(rec, false); return false end

    B.settle(rec, true)
    rec.bossWritten = true
    rec.bossId = bossId
    rec.bossLevel = level
    rec.baseGid = gid
    rec.basePos = pos
    X.stats.bosses = X.stats.bosses + 1
    G.later(B.FOLLOW_MS, function() B.followUp(key, bossId) end)
    B.queueAnnounce(bossId, rec.bossFaction or rec.faction, alpha)

    if cfg.raiseGoons then
      local levels = {}
      for slot = 2, n do
        local m = G.memberInfo(inc, slot)
        levels[slot] = m and m.level or nil
      end
      local plan = R.goonRaises(levels, n, level - cfg.goonLevelOffset)
      local done = 0
      for _, p in ipairs(plan) do
        if G.setMemberLevel(inc, p.slot, p.to) then done = done + 1 end
      end
      X.log(string.format("goons: %d of %d raised to %d (boss level %d - %d), none lowered", done, math.max(n - 1, 0), level - cfg.goonLevelOffset, level, cfg.goonLevelOffset))
    else
      X.log("goons: left as the game made them (raiseGoons is off)")
    end
    return true
  end

  -- The announcement of a tower boss raid (config.announce, default on); never for an alpha raid. Off: nothing here makes any call, any lookup or any timer.
  -- On: the text is made from plain values (the boss name table of the config and the faction word) and the send is QUEUED with
  -- the same delay-0 timer as the other work, so the game's function is never called inside the wave's hook frame.
  function B.queueAnnounce(bossId, faction, alpha)
    if alpha then return false end   -- an alpha raid is a surprise (PK, 2026-12-05): no message, whatever config.announce says
    if not cfg.announce then return false end
    local text, why = R.announceText(cfg, bossId, faction)
    if not text then X.log("announcement NOT sent: " .. tostring(why)); return false end
    if not G.later(B.DEFER_MS, function() B.sendAnnounce(text) end) then
      X.log("announcement NOT sent: the game-thread timer could not be set")
      return false
    end
    return true
  end

  -- Send one system message through the game's own function and say so. `fromDev` (the developer verb) logs the length of the
  -- text, not the text itself: a developer's text is free and may carry anything.
  function B.sendAnnounce(text, fromDev)
    local ok, why = G.announce(text)
    local shown = fromDev and ("a developer text of " .. #text .. " character(s)") or text
    if ok then X.log("announcement sent: " .. shown) else X.log("announcement FAILED (" .. shown .. "): " .. tostring(why)) end
    return ok, why
  end

  -- Log only, like the probe's FOLLOWUP: some seconds after the boss write, is the raid still there, how many of its
  -- members spawned, and does a character with the boss id (or any GYM_ id) exist? Nothing is changed. It is the
  -- only way to see a boss that never spawned as a raider.
  function B.followUp(key, bossId)
    local inc = G.incidentByKey(key)
    local scanned, boss, gym = G.scanBoss(bossId)
    local head
    if inc then
      head = string.format("raid found, SpawnedCount=%s of MemberCount=%s, handles=%s", X.text.fmt(G.readNum(inc, "SpawnedCount")),
        X.text.fmt(G.readNum(inc, "MemberCount")), X.text.fmt(G.handleCount(inc)))
    else
      head = "raid not found again (it may have ended)"
    end
    X.log(string.format("boss FOLLOWUP +%ds: %s | characters scanned=%d, %s present=%d, any GYM_ id present=%d%s", B.FOLLOW_MS // 1000, head,
      scanned, bossId, boss, gym, boss == 0 and " -> the boss is not among the live characters" or ""))
  end

  -- The boss of a tracked raid died: one grant pass. Receivers: the connected players within the radius of the raided base
  -- or of the place the boss died (`bossPos`, nil when it could not be read: the raiders fight where they are hit, config.fightBack)
  -- and, with config.lootTo "clan in base", members of its clan. Each receiver has his own rolls. A player whose position is
  -- unknown gets nothing. The log counts receivers; it never names one.
  function B.grantLoot(rec, bossPos)
    local alpha = rec.alphaPick ~= nil   -- an alpha's bonus is a second copy of its own map drop (the game gives the first)
    local plan = X.prep.lootPlan
    local kind = alpha and "alpha" or "boss"
    local drop
    if alpha then
      drop = R.dropFor(X.prep.alphaDrop, rec.bossId, rec.bossLevel)
      if not drop then
        X.log("alpha died: no drop row of " .. tostring(rec.bossId) .. " was read, nothing of Reprisal's to grant (the game's own drop stays)")
        return
      end
    elseif not plan or plan.lines == 0 then
      X.log(kind .. " died: the loot table is empty or was not loaded, nothing to grant")
      return
    end
    local pos, base
    base = G.baseByGuid(G.bases(), rec.baseGid)
    if base and base.pos then pos = base.pos end
    pos = pos or rec.basePos
    if not pos then X.log(kind .. " died: the raided base has no known position, loot NOT granted"); return end
    local bracket = R.bracketOf(rec.bossLevel or cfg.minLevel)
    local near, all = G.playersNear(pos, cfg.playerRadiusCm, bossPos)
    local receivers = near
    local where = bossPos and "in the base or near the boss" or "in the base (the boss's place could not be read)"
    local how = "anyone " .. where
    if cfg.lootTo == "clan in base" then
      local group = rec.group
      local gwhy
      if not group and base then group, gwhy = G.baseGroup(base.model) end
      if not group then
        X.log("loot: the clan cannot be read (" .. tostring(gwhy or "the base's clan is not known") .. "): falling back to anyone in the base")
      else
        -- a member receives, a player of another clan does not, a player whose clan cannot be read counts as anyone in the base
        receivers, how = {}, "members of the raided clan " .. where
        local unreadable, firstWhy = 0, nil
        for _, e in ipairs(near) do
          local clan, cwhy = G.playerClan(e.state, group)
          if clan == nil then
            unreadable = unreadable + 1
            firstWhy = firstWhy or cwhy
          end
          if clan ~= "other" then receivers[#receivers + 1] = e end
        end
        if unreadable > 0 then
          X.log("loot: the clan cannot be read for " .. unreadable .. " player(s) in the base (" .. tostring(firstWhy) .. "): they receive as anyone in the base")
          how = how .. " and players whose clan cannot be read"
        end
      end
    end
    local granted, failed = 0, 0
    for i, e in ipairs(receivers) do
      local rolled = alpha and R.rollDrop(drop, X.rng) or R.rollBracket(plan, rec.bossId, bracket, X.rng)
      local allOk = e.state ~= nil
      if e.state then
        for _, r in ipairs(rolled) do
          local code, err = G.grant(e.state, r.item, r.count)
          if code ~= 0 then
            allOk = false
            X.log("loot grant failed for " .. r.item .. " x" .. r.count .. ": " .. (code and ("result code " .. tostring(code)) or tostring(err)))
          end
        end
      else
        X.log("loot: a receiver has no inventory object, nothing given to them")
      end
      X.log(string.format("loot receiver %d of %d%s: %s", i, #receivers, alpha and " (alpha)" or "", R.lootText(rolled)))
      if allOk then granted = granted + 1 else failed = failed + 1 end
    end
    X.stats.loots = X.stats.loots + 1
    X.log(string.format("loot granted%s: %s (boss level %s, %s) | %d receiving player(s), %d failed, %d connected player(s) not receiving",
      alpha and " (alpha)" or "", alpha and ("its own map drop again, drop row level " .. drop.level) or ("bracket " .. bracket),
      X.text.fmt(rec.bossLevel), how, granted, failed, #all - #receivers))
  end

  -- ---------------------------------------------------------------- the negotiator, the cancel price, the waves

  -- The negotiator is the visitor incident's own character (BP_PalIncidentInvaderVisitorNPC); his price is
  -- PalNegotiatorComponent.InvaderCancelCost, set by the component's own Setup() once every visitor has spawned
  -- (OnAllCharacterSpawned), so it is read and written only after that, from a queued poll that looks the visitor incident up
  -- again by its key (no game object is kept). The game sends him BEFORE his raid, and nothing readable while he stands tells the
  -- raid's kind or whether it will carry a boss (seen live 2026-12-05). So the boss roll of that raid is made HERE, when he
  -- stands and his price is set: the pre-roll (a plain value per base, preRolls[base key]). A hit raises his price; the raid that
  -- follows uses the pre-roll instead of a new draw (B.claimPreRoll at its start, B.takePreRoll when it decides). "off": he is
  -- sent away as soon as he stands.
  B.NEGO_POLL_MS = 2000
  B.NEGO_TRIES = 45
  B.NEGO_DESTROY_MS = 1000
  B.NEGO_TTL = 1800   -- seconds a pre-roll waits for its raid
  local visitors, preRolls = {}, {}   -- plain tables: visitors[incident key], preRolls[base key]

  local function capped(t, max)
    local n, oldestKey, oldest = 0, nil, nil
    for k, v in pairs(t) do
      n = n + 1
      local at = type(v) == "table" and v.at or 0
      if not oldest or at < oldest then oldestKey, oldest = k, at end
    end
    if n > max and oldestKey then t[oldestKey] = nil end
  end

  local function baseText(e) return e.baseIndex and tostring(e.baseIndex) or "?" end

  -- Hook frame, plain values only: a visitor incident (InvaderType 2, the negotiator) reached one of the two seams.
  function B.visitorSeen(key, seam)
    local e = visitors[key]
    if not e then
      e = { key = key, at = X.now(), tries = 0, dev = {} }
      visitors[key] = e
      capped(visitors, 16)
    end
    if cfg.dev and not e.dev[seam] then
      e.dev[seam] = true
      local t = X.now()
      G.later(B.DEFER_MS, function() B.visitorDiag(key, seam, t) end)
    end
    if not e.watching then
      e.watching = true
      G.later(B.NEGO_POLL_MS, function() B.watchVisitor(key) end)
    end
  end

  -- Developer log only: when the negotiator's seams fire, with what, so a live raid shows their order.
  function B.visitorDiag(key, seam, t)
    local inc = G.incidentByKey(key)
    if not inc then X.log("dev: visitor seam " .. seam .. " at t=" .. t .. ": the incident is not found again"); return end
    local base = G.targetBase(inc, G.bases())
    local ids = {}
    for i = 1, (G.memberCount(inc) or 0) do local m = G.memberInfo(inc, i); ids[#ids + 1] = m and m.id or "?" end
    X.log(string.format("dev: visitor seam %s at t=%d: base %s, InvaderType %s, members [%s], chosen row %s", seam, t,
      base and tostring(base.index) or "?", X.text.fmt(G.readNum(inc, "InvaderType")), table.concat(ids, ","), G.readStr(inc, "ChosenInvaderDataRowName")))
  end

  -- Queued poll: wait for the negotiator to stand (his pawn and component). "off": send him away. "on": wait for his price to be
  -- set, then make the pre-roll of his raid (once).
  function B.watchVisitor(key)
    local e = visitors[key]
    if not e or e.done then return end
    e.tries = e.tries + 1
    local function again(why)
      if e.tries >= B.NEGO_TRIES then
        e.done = true
        X.log("negotiator not handled: " .. tostring(why) .. " (" .. e.tries .. " tries)")
        return
      end
      G.later(B.NEGO_POLL_MS, function() B.watchVisitor(key) end)
    end
    local inc = G.incidentByKey(key)
    if not inc then e.done = true; return end
    local nz, why = G.negotiatorOf(inc)
    if not nz then return again(why) end
    local base = G.targetBase(inc, G.bases())
    e.baseKey, e.baseIndex = base and base.gid and G.guidKey(base.gid) or nil, base and base.index or nil
    if not e.found then
      e.found = true
      if cfg.dev then
        X.log(string.format("dev: negotiator found at base %s after %d poll(s): InvaderCancelCost=%s DestroyBeforeInvadeSeconds=%s FadeOutDestroyDelaySeconds=%s",
          baseText(e), e.tries, X.text.fmt(G.readNum(nz.comp, "InvaderCancelCost")), X.text.fmt(G.readNum(nz.comp, "DestroyBeforeInvadeSeconds")),
          X.text.fmt(G.readNum(nz.comp, "FadeOutDestroyDelaySeconds"))))
      end
    end
    if R.negotiatorLeaves(cfg.negotiator) then e.done = true; return B.dismissNegotiator(e, inc, nz) end
    local cost = G.readNum(nz.comp, "InvaderCancelCost")
    if not (cost and cost > 0) then return again("his price is not set yet") end
    e.done = true
    B.preRoll(e, base, nz)
  end

  function B.dismissNegotiator(e, inc, nz)
    local okF, errF = G.finishIncident(inc)
    local actor = nz.actor
    local who = string.format("negotiator at base %s sent away (negotiator = \"%s\")", baseText(e), cfg.negotiator)
    G.later(B.NEGO_DESTROY_MS, function()
      local body
      if not G.valid(actor) then body = "his body is already gone"
      else
        local okD, errD = G.destroyActor(actor)
        body = okD and "his body removed" or ("his body NOT removed: " .. tostring(errD))
      end
      X.log(string.format("%s: his visit ended with Finish (%s), %s", who, okF and "called" or ("FAILED: " .. tostring(errF)), body))
    end)
  end

  -- The boss roll of the raid that follows this negotiator, made now (queued context): the clan of the base as the raid's own
  -- preparation reads it (the unknown-clan counter when it cannot be read, as B.count), the chance of the clan's current step,
  -- the same draw rule as B.decide. It counts nothing: the raid counts itself when it decides. A hit raises his price.
  function B.preRoll(e, base, nz)
    X.world.sync()   -- the world's own chance and price percent, as the raid's preparation does (once per world, a no-op after)
    if not e.baseKey then X.log("boss raid not foreseen: the negotiator's base could not be found"); return end
    local clan
    local g, gwhy = G.baseGroup(base.model)
    if g then clan = R.clanKey(copyGid(g)) end
    if not clan then
      clan = R.UNKNOWN_CLAN
      X.log("the negotiator's clan cannot be read (" .. tostring(gwhy or "the guild id is not four numbers") .. "): the shared \"unknown clan\" counter is used")
    end
    local step = X.chance.step(clan)
    local chance = R.chanceAt(cfg, step)
    local hit, draw
    if chance >= 1 then hit = true elseif chance <= 0 then hit = false else draw = X.rng(); hit = draw < chance end
    local pre = { at = X.now(), hit = hit, draw = draw, chance = chance, step = step, clan = clan, used = false }
    preRolls[e.baseKey] = pre
    capped(preRolls, 32)
    local drew = draw and string.format("drew %.3f, a boss needs less than %.3f", draw, chance) or string.format("no draw, the chance (%s) decides alone", X.chance.percent(step))
    if hit then
      X.log(string.format("boss raid foreseen at base %s: %s; %s", baseText(e), drew, B.raisePrice(nz)))
    else
      X.log(string.format("no boss foreseen at base %s: %s", baseText(e), drew))
    end
  end

  -- The boss raid's price: the game's own, multiplied once (floor(old * percent / 100)), read back. Returns the end of the log line.
  function B.raisePrice(nz)
    local pct = cfg.bossCancelPercent
    local old = math.tointeger(G.readNum(nz.comp, "InvaderCancelCost"))
    if not old then return "cancel price NOT raised: InvaderCancelCost is not readable" end
    if pct <= 100 then return string.format("cancel price %d left as it is (100%%)", old) end
    local new = R.cancelPrice(old, pct)
    local ok, back, err = G.writeNumber(nz.comp, "InvaderCancelCost", new)
    if ok and back == new then return string.format("cancel price %d -> %d (%d%%)", old, new, pct) end
    return string.format("cancel price NOT raised: wanted %d, the write %s and it reads %s", new,
      ok and "went through" or ("failed (" .. tostring(err) .. ")"), X.text.fmt(back))
  end

  -- The raid's start (queued context, once per raid, once its base is known): the newest pre-roll of its base, made before the
  -- raid's record started and not claimed by any raid yet, is this raid's. A pre-roll belongs to the first raid that starts after
  -- it, whatever that raid is (a raid of Pals with no alpha never uses it): the next raid never inherits it.
  function B.claimPreRoll(rec)
    if rec.preClaimed or not (rec.pre and rec.pre.gid) then return end
    rec.preClaimed = true
    local p = preRolls[G.guidKey(rec.pre.gid)]
    if p and not p.claimed and rec.startedAt and p.at <= rec.startedAt then
      p.claimed = true
      rec.preRoll = p
    end
  end

  -- B.decide, pure: the pre-roll claimed by this raid, once, while it is not older than B.NEGO_TTL; nil: the raid rolls itself.
  function B.takePreRoll(rec)
    local p = rec.preRoll
    if not p or p.used or X.now() - p.at > B.NEGO_TTL then return nil end
    p.used = true
    return p
  end

  -- THE WAVES (config.waveChange, experimental). Plain values, run when the roll says boss, once per raid.
  -- A tower raid draws 4 or 5 waves (X.rng) and the boss goes in the new last wave; an alpha raid of a 5-wave group is cut to 4
  -- with the alpha already in wave 4. The live count is PalInvaderInfo.WaveMax of the raid's base, written from a queued task and
  -- read back; a write that fails or does not stay puts today's behaviour back (B.waveFailed).
  function B.planWaves(key, rec)
    local total, alpha = rec.total, rec.alphaRaid == true
    local function say(text) X.log("waves: " .. text) end
    if not total then say("left as they are, the group's wave count is unknown"); return end
    if not alpha and rec.wave >= total then
      say(string.format("left as they are, the roll came at wave %d, the group's last of %d", rec.wave, total))
      return
    end
    local draw = (not alpha) and X.rng() or nil
    local n = R.wavePlan(alpha, total, draw)
    if not n then say(string.format("an alpha raid of a group of %d waves keeps them", total)); return end
    if n == total then say(string.format("the draw (%d) is the group's own wave count, nothing to write", n)); return end
    rec.waveTarget = n
    rec.waveState = "pending"
    if not alpha then rec.bossWave = n end
    say(string.format("%s raid of a group of %d waves: %d waves%s, the live wave count is written next", alpha and "an alpha" or "a tower boss", total, n,
      draw and string.format(" (drew %.3f)", draw) or ""))
    G.later(B.DEFER_MS, function() B.writeWaves(key, rec) end)
  end

  function B.waveFailed(rec, why)
    rec.waveState = "failed"
    if not rec.alphaRaid then rec.bossWave = nil end
    X.log("waves: NOT changed (" .. tostring(why) .. "), the raid goes on as before: " ..
      (rec.alphaRaid and "the alpha stays in wave " .. tostring(rec.bossWave or R.ALPHA_LAST_WAVE) .. " and the group's wave 5 still comes"
        or ("the boss goes in the group's last wave, " .. tostring(rec.total))))
  end

  -- Seen live 2026-12-06: at the wave-1 seam the raid's PalInvaderInfo still read WaveMax=0 and bIsFirstWaveStarted=false, and
  -- the game set its own count after a write made then. So the write waits until the game has started the first wave, and the
  -- count is read again B.WAVE_CHECK_MS later: a count the game set back is a failed write (B.waveFailed).
  local function waveInfo(key, rec)
    local gid = rec.pre and rec.pre.gid
    if not gid then
      local inc = G.incidentByKey(key)
      local base = inc and G.targetBase(inc, G.bases())
      gid = base and base.gid
    end
    if not gid then return nil, "the raided base could not be found" end
    local info, how = G.invaderInfo(gid)
    if not info then return nil, "no PalInvaderInfo for the base: " .. tostring(how) end
    return info, how
  end

  function B.writeWaves(key, rec, tries)
    tries = tries or 0
    if rec.waveState ~= "pending" then return end   -- given up meanwhile (B.waveGiveUp)
    local info, how = waveInfo(key, rec)
    if not info then return B.waveFailed(rec, how) end
    local okS, started = G.read(info, "bIsFirstWaveStarted")
    if not (okS and started == true and (G.readNum(info, "WaveMax") or 0) > 0) then
      if tries >= B.WAVE_TRIES then
        return B.waveFailed(rec, string.format("the game had not started the raid's first wave after %d s (%s)", B.WAVE_TRIES * B.WAVE_RETRY_MS // 1000, G.invaderInfoText(info)))
      end
      if tries == 0 then X.log("waves: the raid's wave info is not set yet (" .. G.invaderInfoText(info) .. "): the write waits for the game's first wave") end
      G.later(B.WAVE_RETRY_MS, function() B.writeWaves(key, rec, tries + 1) end)
      return
    end
    X.log("waves: the raid's PalInvaderInfo found by " .. how .. ": " .. G.invaderInfoText(info))
    local want = rec.waveTarget
    local ok, back, err = G.writeNumber(info, "WaveMax", want)
    if ok and back == want then
      rec.waveState = "ok"
      X.log(string.format("waves: WaveMax written, %d (reads back %s) | %s", want, X.text.fmt(back), G.invaderInfoText(info)))
      G.later(B.WAVE_CHECK_MS, function() B.checkWaves(key, rec) end)
    else
      B.waveFailed(rec, string.format("WaveMax %s, reads %s, wanted %d", ok and "written" or ("write failed: " .. tostring(err)), X.text.fmt(back), want))
    end
  end

  function B.checkWaves(key, rec)
    if rec.waveState ~= "ok" then return end
    local info, how = waveInfo(key, rec)
    if not info then X.log("waves: the count could not be read again (" .. tostring(how) .. ")"); return end
    local now = G.readNum(info, "WaveMax")
    if now == rec.waveTarget then
      X.log(string.format("waves: WaveMax still %d after %d s", now, B.WAVE_CHECK_MS // 1000))
    else
      B.waveFailed(rec, string.format("the game set WaveMax back to %s after the write", X.text.fmt(now)))
    end
  end

  -- The record's live wave count: the written one, or the group's own.
  function B.liveTotal(rec)
    if rec.waveTarget and rec.waveState ~= "failed" then return rec.waveTarget end
    return rec.total
  end

  -- The write did not answer before the group's last wave: today's behaviour (hook frame, plain values).
  function B.waveGiveUp(rec)
    if rec.waveState == "pending" and rec.total and rec.wave >= rec.total then B.waveFailed(rec, "no answer before the group's last wave") end
  end

  -- A wave beyond the group's own: the members of the group's last wave, on the slots the game gave (never grows the array).
  function B.extraWave(inc, rec, group)
    local n, why = G.memberCount(inc)
    if not n or n < 1 then
      X.log(string.format("waves: wave %d is beyond the group's own %d and the game gave it no member (%s): the array is not grown", rec.wave, rec.total, tostring(why or "empty")))
      return false
    end
    local plan, pwhy = R.turnPlan(X.prep.members, group, rec.total, n)
    if not plan then X.log("waves: wave " .. rec.wave .. " beyond the group's own keeps the game's members: " .. tostring(pwhy)); return false end
    local done = 0
    for i, slot in ipairs(plan.slots) do
      if G.setMemberKind(inc, i, slot.id, slot.otomo) then done = done + 1 end
    end
    X.log(string.format("waves: wave %d is beyond the group's own %d: its %d members are those of wave %d of %s%s", rec.wave, rec.total, n, plan.wave, group,
      done < n and (" (" .. (n - done) .. " not written)") or ""))
    return done > 0
  end

  -- DEVELOPER: a forced raid (dev `raid <base> <clan>`). At the raid's start, outside any frame: the pending force is taken by
  -- the first raid at its base, or dropped when it waited longer than B.FORCE_SECONDS.
  function B.claimForce(rec, base)
    local f = X.devForce
    if X.now() - f.at > B.FORCE_SECONDS then
      X.devForce = nil
      X.log("dev force dropped: no raid came at base " .. f.index .. " within " .. B.FORCE_SECONDS // 60 .. " min")
      return
    end
    if not R.sameGid(f.gid, base.gid) then return end
    X.devForce = nil
    rec.forced = f
    X.log("dev force: this raid at base " .. f.index .. " becomes " .. f.faction .. " with " .. f.bossId)
  end

  -- At the forced raid's first wave (hook frame, plain values): no roll and no gate, the boss is the clan's; the wave count
  -- becomes that of the clan's group of the raid's grade, written like config.waveChange's (B.writeWaves), so the boss comes in
  -- the clan's last wave and the title can follow.
  function B.forceDecide(key, rec, group)
    local f = rec.forced
    B.count(rec)
    rec.decided = "hit"
    rec.bossRaid = true
    rec.chosenBoss = f.bossId
    rec.bossFaction = f.faction
    -- config.waveChange draws nothing for it: the clan's count is the plan
    rec.wavePlanned = true
    local _, grade = R.parseGroup(group)
    if type(grade) ~= "number" then grade = R.groupGrade(group) end
    local tgroup = R.targetGroup(f.faction, grade)
    local own = tgroup and X.prep.waves and X.prep.waves[tgroup]
    local n, drew = own, nil
    if own and cfg.waveChange then   -- a tower boss raid has 4 or 5 waves (PK), a forced one too
      drew = X.rng()
      n = R.wavePlan(false, own, drew)
    end
    X.log(string.format("dev force: %s (%s waves) turns to %s (%s waves), boss %s%s", tostring(group), tostring(rec.total or "?"),
      tostring(tgroup or "no group of that grade"), tostring(own or "?"), f.bossId,
      drew and string.format(" | waveChange: %d waves (drew %.3f)", n, drew) or ""))
    if n and rec.total and n ~= rec.total then
      rec.waveTarget = n
      rec.waveState = "pending"
      rec.bossWave = n
      G.later(B.DEFER_MS, function() B.writeWaves(key, rec) end)
    end
  end

  -- A raid's roll said boss: the waves (the price was set when its negotiator stood).
  function B.afterHit(key, rec)
    if cfg.waveChange and not rec.wavePlanned then rec.wavePlanned = true; B.planWaves(key, rec) end
  end

  X.boss = B
  return B
end
