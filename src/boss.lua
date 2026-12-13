-- Reprisal: what the mod does to a raid and after it. Loaded as `return function(X) ... end`. In file order: the beaten-boss gate
-- (evaluateGate), eligibility and the rising chance (eligibility, count, decide, settle), the queued raid preparation (prepareRaid),
-- the boss level on live data (computeLevel), turning a raid to another clan (turnRaid, retitle), placing the boss (place), the
-- announcement, and the loot of its death (grantLoot). The negotiator and his pre-roll are in negotiator.lua.
-- No player name, id or address goes into a log line: players are counted, never named.
return function(X)
  local R, G = X.rules, X.game
  local cfg = X.cfg
  local B = {}

  -- Work that must not run inside a hook frame is queued with this delay (the probe's own ExecuteInGameThread-
  -- WithDelay(0, ...) call) and runs on the game thread after the hook returned.
  B.DEFER_MS = 0
  B.RETRY_MS = 3000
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
        -- the field alphas this member has defeated: they feed the alpha gate (d.alphaKeySet, then rec.alphaGate); the developer verb `beaten` lists them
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
    return cfg.alphas ~= false and (cfg.alphaChance or 0) > 0 and X.prep.alphas ~= nil and #X.prep.alphas > 0
  end

  -- Is any kind of boss possible at all? (the chance only counts when one could come)
  function B.anyBoss()
    return #B.bossIds() > 0 or B.alphasOn()
  end

  -- The alphas a raid of Pals can bring, from plain values only (rec.pre, rec.alphaGate): the same shape of answer as B.randomEligibility:
  -- "yes", a note and the list; "no" and one line that says why; or "pending" and the line.
  function B.alphaEligibility(rec)
    local level = rec.pre and rec.pre.escort   -- an alpha comes at your level, the plain average (PK, 2026-12-07)
    -- alphasAnyRegion (the default, PK 2026-12-07): any region; off, only an alpha of the raid's own region, unless bossChoice is "random"
    local region = (not cfg.alphasAnyRegion and cfg.bossChoice ~= "random") and (rec.alphaRegion or "?") or nil
    local state, list, c, guessed = R.alphaEligible(X.prep.alphas, level, cfg.requireBeaten, rec.alphaGate, cfg.gateUnreadable, region)
    if state == "pending" then
      return "pending", level and "the alpha gate has no answer yet" or "the alpha level is not prepared yet"
    elseif state == "no" then
      return "no", string.format("no alpha qualifies (alpha level %s: %d above it, %d spawner(s) not beaten, %d gate unreadable%s)",
        tostring(level), c.above, c.notBeaten, c.unreadable,
        (region and c.otherRegion > 0) and string.format(", %d of another region than %s", c.otherRegion, region) or "")
    end
    return "yes", string.format("%d of %d alpha(s) qualify at alpha level %d%s%s", #list, #X.prep.alphas, level,
      (region and c.otherRegion > 0) and (" in region " .. region) or "",
      guessed and ", the gate being unreadable and config.gateUnreadable \"boss\"" or ""), list
  end

  -- The draw of an alpha raid, once per raid, in this order: how many (R.alphaCountFor: x = the raid's size, rolled just before in
  -- B.decide, times the growth with the wave's average level, no wave read yet meaning growth x1 and the log saying so; the whole
  -- part is sure, one more comes by chance with the rest), which (each one uniform by X.rng(), R.pickAlphas) and in which waves
  -- (R.alphaPlan: each alpha draws its own wave from `earliest`, the first wave not gone yet, up to the last alpha wave); kept in
  -- the record.
  function B.chooseAlpha(rec, eligible, earliest)
    local last = R.lastBossWave(rec) or 1
    local from = math.min(math.max(1, earliest or rec.wave or 1), last)
    local m = rec.sizeM or 1
    -- the growth counts only for a raid that is enhanced (its waves grow by it); one that is not counts as x1, growth included
    local growth = cfg.raidGrowth == true and rec.enhanced == true
    local g = R.growthFactor(growth, rec.waveAvg)
    local n, c = R.alphaCountFor(m, g, X.rng)
    local why = (cfg.raidGrowth == true and not growth) and "x1.00 (not enhanced)" or growth and (rec.waveAvg and string.format("x%.2f at level %s", g, X.text.fmt(math.floor(rec.waveAvg * 10 + 0.5) / 10)) or "x1.00 (no wave average on the record)") or "off"
    if c.roll then
      X.log(string.format("alpha count: size x%.2f, growth %s -> %d + roll %.2f against %s%%: %d alpha(s)", m, why, c.base, c.roll,
        X.text.fmt(math.floor(c.chance * 1000 + 0.5) / 10), n))
    else
      X.log(string.format("alpha count: size x%.2f, growth %s -> %d alpha(s)%s", m, why, n,
        c.x <= 1 + 1e-9 and " (at least 1)" or (c.base >= 4 and c.x > 4 + 1e-9) and " (at most 4)" or ""))
    end
    local picks = R.pickAlphas(eligible, n, X.rng)
    local plan, first = R.alphaPlan(n, last, from, X.rng)
    rec.alphaPicks, rec.alphaPick, rec.alphaNext, rec.alphaPlan = picks, picks[1], 0, plan
    rec.bossWave = first
    local waves = {}
    for w = 1, last do if plan[w] then waves[#waves + 1] = plan[w] > 1 and (w .. " (x" .. plan[w] .. ")") or tostring(w) end end
    X.log(string.format("alpha plan: %d alpha(s) at waves %s (of waves %d..%d)", n, table.concat(waves, ", "), from, last))
    if #picks == 1 then
      local pick = picks[1]
      X.log(string.format("alpha chosen: %s (%s, map level %d, spawner %s) among %d, it comes at wave %s", pick.id, pick.name, pick.level,
        pick.spawner, #eligible, tostring(R.bossWaveOf(rec) or "?")))
    else
      local names = {}
      for i, p in ipairs(picks) do names[i] = p.id .. " (" .. p.name .. ")" end
      X.log(string.format("alphas chosen: %d among %d: %s", #picks, #eligible, table.concat(names, ", ")))
    end
    return picks[1]
  end

  -- The alphas of the wave now taking its turn: as many of the record's next picks as the plan gives this wave. `room` is the
  -- wave's member count (after its growth): a wave never takes more alphas than it holds; the extra ones move to the next planned
  -- wave (which checks its own room when its turn comes) or are dropped, with a log line. nil room (unread): the plan as it is.
  function B.alphasForWave(rec, room)
    local picks, out = rec.alphaPicks or { rec.alphaPick }, {}
    local per = rec.alphaPlan and rec.alphaPlan[rec.wave] or 1
    if rec.alphaPlan then
      local extra, nextWave
      per, extra, nextWave = R.fitAlphaPlan(rec.alphaPlan, rec.wave, room)
      if extra > 0 then
        if nextWave then X.log(string.format("alpha plan: wave %d holds %d member(s), %d alpha(s) move to wave %d", rec.wave, room, extra, nextWave))
        else X.log(string.format("alpha plan: wave %d holds %d member(s), %d alpha(s) dropped (no later wave in the plan)", rec.wave, room, extra)) end
      end
    end
    for i = 1, per do
      local k = (rec.alphaNext or 0) + i
      out[i] = picks[((k - 1) % #picks) + 1]
    end
    rec.alphaNext = (rec.alphaNext or 0) + per
    return out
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

  -- A clan's counter key, or, when it could not be read, the shared "unknown clan" counter, with a line that says whose clan and why.
  local function clanOrUnknown(clan, whose, why)
    if clan then return clan end
    X.log(whose .. " cannot be read (" .. tostring(why) .. "): the shared \"unknown clan\" counter is used")
    return R.UNKNOWN_CLAN
  end

  -- EVERY raid counts (PK, 2026-12-03: "each raid increase it by 5%"): a raid raises its clan's chance one step, ONCE, whatever
  -- it is: a raid of Pals, a faction with no boss, a raid that is not eligible, a roll that missed, a roll that hit. It is the
  -- only place a counter goes up. The step is raised AT ONCE, so a raid that ends early or dies in a server restart has already
  -- counted; a placed boss puts the clan back to the first step (B.settle). Pure on plain values: the clan was read outside the
  -- frame, the counters are in memory, the file is written later from a timer. `why` makes the log line of a raid that takes
  -- no roll (the roll writes its own). Returns the step the clan stood at BEFORE this raid: the chance this raid rolls at.
  function B.count(rec, why)
    if rec.counted then return rec.stepAt end
    local clan = clanOrUnknown(rec.clan, "the raided clan", rec.clanWhy or "no clan was read")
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

  -- The number drawn, so a log can show the dice: a boss needs a draw BELOW the chance.
  local function drewText(draw, chance)
    return string.format("drew %.3f, a boss needs less than %.3f", draw, chance)
  end

  -- The chance roll, ONCE per raid, from the moment the raid is known to be eligible and before its last wave is written.
  -- Only an eligible raid rolls, at the chance its clan had before this raid counted (B.count). A raid that is not eligible is
  -- counted and takes no roll; one whose answer is not there yet waits. A raid counted as not eligible that becomes eligible at
  -- a later wave (its level rose) still rolls at the chance it started with, and is not counted twice.
  -- Returns "hit", "miss", "no" or "pending".
  -- earliest: the first wave whose seam has not passed (this wave in a wave frame; the next one from a queued task).
  function B.decide(rec, bossId, earliest)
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
    -- the roll made when this raid's negotiator stood, if it has one (the negotiator's pre-roll, negotiator.lua): its hit stands in for the draw.
    -- A raid of Pals rolls its alphas at their own fixed chance (config.alphaChance), never the clan's, unless its negotiator's roll
    -- said boss: his raised price promised one, so its alphas come (PK, 2026-12-10, "A: alpha instead"). A negotiator's roll that
    -- said no boss leaves a raid of Pals its own roll.
    local pre = X.negotiator.takePreRoll(rec)
    if alpha and pre and not pre.hit then pre = nil end
    local chance, hit, draw
    if pre then
      step, chance, hit, draw = pre.step, pre.chance, pre.hit, pre.draw
    elseif alpha then
      chance = cfg.alphaChance
      hit, draw = R.roll(chance, X.rng)
    else
      chance = R.chanceAt(cfg, step)
      hit, draw = R.roll(chance, X.rng)
    end
    local pct = (alpha and not pre) and (X.text.fmt(chance * 100) .. "% (the alphas' own, fixed)") or X.chance.percent(step)
    -- the number drawn, so a log can show the dice
    local drew = draw and (" | " .. drewText(draw, chance)) or " | no draw, the chance decides alone"
    local says = pre and "the roll made when the negotiator came says " or "the roll says "
    if hit then
      rec.decided = "hit"
      -- B.settle puts the clan back to the first step when the boss is placed
      X.log(string.format("%s: step %d, %s: %sboss%s, %s%s", alpha and "alpha chance" or "boss chance", step, pct, says,
        (alpha and pre) and " (alphas: this raid is of Pals)" or "",
        alpha and "the alphas' waves are drawn next" or "it comes at the last wave", drew))
      if alpha then
        -- an alpha raid is a boss raid: always enhanced (cfg.enhancedBoss on) or enhanced by its one chance roll (off); either way
        -- its size is known now, before its alphas are drawn (they follow it: a raid that is not enhanced counts as x1, one alpha)
        B.settleEnhanced(rec)
        B.chooseAlpha(rec, eligible, earliest or rec.wave)
      elseif random then B.chooseBoss(rec, eligible) end
    else
      rec.decided = "miss"
      local now = rec.raisedTo
      X.log(string.format("%s: step %d, %s: %s, the clan's chance rises to %s (step %d)%s", alpha and "alpha chance" or "boss chance", step, pct,
        pre and (says .. "no boss") or "no boss this time", X.chance.percent(now), now, drew))
    end
    return rec.decided
  end

  -- The end of an eligible raid whose roll said boss: the boss was placed (the clan's chance goes back to the start) or it was
  -- not (the step already raised when the raid counted stays, as for any raid without a boss: nothing more moves). Once per raid: B.place is the only caller and R.takeBossTurn lets it run once.
  -- A hit that never reaches this (the raid ends early, a restart) also ends one step up, because B.count raised it.
  function B.settle(rec, placed)
    if rec.decided ~= "hit" then return end
    if rec.alphaRaid then   -- the alphas have their own chance: the clan's boss chance is left where the raid's count put it
      if placed then X.log("alphas placed: the clan's boss chance stays at " .. X.chance.percent(rec.raisedTo or 0) .. " (the alphas have their own chance)") end
      return
    end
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

  -- The gate and the clan of a raid, read from the base in the queued preparation (B.prepareRaid) and kept as plain values in the
  -- record: the gate's answer for each boss id of `ids` (rec.gates, asked once per raid and boss), the alpha gate (rec.alphaGate)
  -- and the raided clan (rec.group, rec.clan, or rec.clanWhy when it could not be read). The alpha gate is read in the same pass as
  -- the tower gates: the raid's kind (humans or Pals) is not known at its start.
  local function readGateAndClan(rec, base, ids)
    local need = {}
    if cfg.requireBeaten and not rec.decided then
      for _, id in ipairs(ids) do if rec.gates[id] == nil then need[#need + 1] = id end end
    end
    local group, gwhy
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
  end

  -- A raid that no boss and no alpha can take is not prepared (hooks.lua onInit): its world's own values still go into cfg, from a
  -- queued task like the preparation's (sync asks the game which world runs, never inside a hook frame). Returns nothing.
  function B.syncWorld()
    X.world.sync()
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
      if wave == 0 and X.dev then X.dev.claim(rec, base) end   -- dev only: a forced raid is claimed at its start
      local level, d = B.computeLevel(base)
      if level and rec.pre and rec.pre.escort < d.escort then rec.pre.escort = d.escort end   -- your level never drops either
      if level and rec.pre and rec.pre.level > level then
        -- the players who stood in the base earlier still count: a reading taken while they fight outside never lowers the boss
        X.log(string.format("boss level kept at %d (prepared at %s): the reading at %s gives %d: %s", rec.pre.level,
          rec.pre.wave == 0 and "the raid's start" or ("wave " .. rec.pre.wave), when, level, B.levelText(d)))
      elseif level then
        rec.pre = { level = level, escort = math.max(d.escort, rec.pre and rec.pre.escort or 0), wave = wave, text = B.levelText(d), notes = d.notes, gid = copyGid(base.gid), pos = copyPos(base.pos) }
        X.log("boss level prepared at " .. when .. ": " .. rec.pre.text)
      else
        X.log("level not prepared at " .. when .. ": " .. tostring(d.reason) .. " (tried again at the next wave)")
      end
      X.negotiator.claimPreRoll(rec)
      readGateAndClan(rec, base, ids)
      local last = R.bossWaveOf(rec)
      if rec.wantBoss and not rec.decided and last and rec.wave < last then B.decide(rec, rec.wantBoss, rec.wave + 1) end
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
      minLevel = cfg.minLevel, maxLevel = ceiling, levelBonus = cfg.levelBonus })
    if not level then
      d.reason = detail
      return nil, d
    end
    d.level, d.average, d.percent, d.bonus, d.raw, d.clamped = level, detail.average, detail.percent, detail.bonus, detail.raw, detail.clamped
    d.palTop = detail.palTop
    d.escort = R.escortLevel(detail.average, ceiling)   -- the escort and the alphas: the plain average (PK, 2026-12-07)
    d.goonTarget = d.escort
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
    return string.format("players in base=%d (levels %s) %s base level=%s average=%s percent=%s bonus=+%s%% raw=%s min=%d ceiling=%s (%s)%s -> %s",
      d.playersInBase or 0, table.concat(d.playerLevels or {}, ","), sample, X.text.fmt(d.baseLevel),
      d.average and string.format("%.2f", d.average) or "n/a",
      X.text.fmt(d.percent), X.text.fmt(d.bonus or cfg.levelBonus or 0), d.raw and string.format("%.2f", d.raw) or "n/a", cfg.minLevel, tostring(d.ceiling), tostring(d.ceilingFrom),
      d.clamped and (" clamped to " .. d.clamped) or "", tostring(d.level or d.reason))
  end

  -- THE ENHANCED RAID (config.enhancedChance, raidSizeMax, raidGrowth): more raiders per wave, inside the wave hook, after the roll
  -- of the boss (B.decide, pure) and before the turn to another clan, the boss and the goons' raise, so they all see the grown
  -- wave. EVERY raid can be one, a raid with no boss included (hooks.lua, the plain path). A raid is enhanced by its own fixed
  -- roll, made once at the first wave this reaches (rec.enhancedRolled, never twice, never for chance 0), or, while cfg.enhancedBoss is
  -- on (the default), because its boss roll hit (rec.decided == "hit": a tower boss or alphas), with no chance roll; with it off,
  -- a boss raid rolls like any raid (B.settleEnhanced). The answer is kept in rec.enhanced and every later
  -- wave follows it. An enhanced raid rolls ONCE how much it grows (B.enhance: +50% up to raidSizeMax, rec.sizeExtra and rec.sizeM)
  -- and keeps it for all its waves. This is the one place that resizes the member array, on purpose: the game's
  -- spawn loop reads the array's length at every turn, so members appended here are spawned. Each added raider copies the
  -- CharacterID, Level and Otomo of one of the game's own members, in turn from the first (R.growSource), read before anything
  -- else writes. MemberCount (goal spacing, "all spawned") is written to the new length and read back. Once per wave
  -- (rec.grownWave). Returns the new member count, or nil when the wave stays as the game made it.
  local function appendMember(inc, i, from)
    local ok, arr = pcall(function() return inc.InvaderMember end)
    if not ok or arr == nil then return false end
    local m
    if not pcall(function() m = arr[i] end) or m == nil then return false end   -- an index one past the end grows the array by one
    local w1 = pcall(function() m.CharacterID = FName(from.id) end)
    local w2 = pcall(function() m.Level = from.level end)
    local w3 = pcall(function() m.Otomo = FName(from.otomo or "no") end)
    return w1 and w2 and w3
  end

  -- The raid is enhanced, from now on: its extra size is rolled once (pure: plain values only, so B.decide can call it). `why` is
  -- the line's reason when there was no chance roll ("boss raid"). A raid already enhanced keeps the size it rolled.
  function B.enhance(rec, why)
    if rec.enhanced or (cfg.raidSizeMax or 100) <= 0 then return end
    rec.enhanced = true
    if why then X.log("enhanced raid: " .. why) end
    local max = cfg.raidSizeMax or 100
    rec.sizeExtra = R.rollExtra(max, X.rng)
    rec.sizeM = R.sizeMultiplier(rec.sizeExtra)
    X.log(string.format("enhanced raid: size +%d%% (up to +%d%%)", rec.sizeExtra, max))
  end

  -- Whether the raid is enhanced, settled once (pure: plain values only; B.decide calls it for the alphas, B.grow for every wave).
  -- A boss raid (rec.decided == "hit": a tower boss or alphas) is enhanced with no roll while cfg.enhancedBoss is on (the default).
  -- With it off, a boss raid rolls enhancedChance once like any raid; the one roll is kept in rec.enhancedRolled and never made
  -- twice, so a raid that rolled before its boss roll said hit keeps that answer. A chance of 0 makes no roll.
  function B.settleEnhanced(rec)
    if rec.enhanced or (cfg.raidSizeMax or 100) <= 0 then return end   -- config.lua raidSizeMax 0: no raid is enhanced, a boss raid either
    local boss = rec.decided == "hit"
    if boss and cfg.enhancedBoss ~= false then B.enhance(rec, "boss raid"); return end
    if rec.enhancedRolled then return end
    rec.enhancedRolled = true
    local chance = cfg.enhancedChance or 0
    if chance > 0 then
      local yes, draw = R.roll(chance, X.rng)
      X.log(string.format("enhanced raid: roll %s against %d%%: %s%s", draw and string.format("%.2f", draw) or "n/a", math.floor(chance * 100 + 0.5), yes and "yes" or "no",
        boss and " (boss raids roll like any raid: enhancedBoss off)" or ""))
      if yes then B.enhance(rec) end
    end
  end

  -- The members of the wave as the game made them, read ONCE per wave, before anything writes (a plain copy per slot), and the
  -- wave's average level (rec.waveAvg, plain, read by B.decide for the alphas' count). Returns the list, or nil and the index of
  -- the first member that is not readable. Nothing is read twice in one wave.
  function B.readWave(inc, rec)
    if rec.waveRead == rec.wave then return rec.waveMembers, rec.waveBad end
    rec.waveRead = rec.wave
    rec.waveMembers, rec.waveBad, rec.waveAvg = nil, nil, nil
    local n = G.memberCount(inc)
    if not n or n < 1 then return nil end
    local from, sum = {}, 0
    for i = 1, n do
      local m = G.memberInfo(inc, i)
      if type(m) ~= "table" or type(m.id) ~= "string" or m.id == "" or type(m.level) ~= "number" then
        rec.waveBad = string.format("%d of %d", i, n)
        return nil, rec.waveBad
      end
      from[i] = m
      sum = sum + m.level
    end
    rec.waveMembers, rec.waveAvg = from, sum / n
    return from
  end

  function B.grow(inc, rec)
    if rec.grownWave == rec.wave then return nil end
    rec.grownWave = rec.wave
    if (cfg.raidSizeMax or 100) <= 0 then return nil end   -- config.lua raidSizeMax 0: no raid is enhanced, a boss raid either
    B.settleEnhanced(rec)
    if not rec.enhanced then rec.waveMembers = nil; return nil end
    local growth = cfg.raidGrowth == true
    local from, bad = B.readWave(inc, rec)
    local n = from and #from
    if not n then
      if bad then X.log(string.format("raid size: wave %d NOT grown, member %s is not readable", rec.wave, bad)) end
      return nil
    end
    local avg = rec.waveAvg
    local target, factor, capped = R.raidTarget(n, rec.sizeM or 1, growth, avg)
    rec.waveMembers = nil
    if capped then
      X.log(string.format("raid size: wave %d capped at %d members (the game's %d, size +%d%%, growth x%.2f at level %s)", rec.wave, R.RAID_CAP, n, rec.sizeExtra or 0,
        factor, X.text.fmt(math.floor(avg * 10 + 0.5) / 10)))
    end
    if target <= n then return nil end
    local failed = 0
    for k = 1, target - n do
      if not appendMember(inc, n + k, from[R.growSource(n, k)]) then failed = failed + 1 end
    end
    local now = G.memberCount(inc) or n
    local wrote = pcall(function() inc.MemberCount = now end)
    local back = G.readNum(inc, "MemberCount")
    X.log(string.format("raid size: wave %d grew from %d to %d members (size +%d%%, %s), MemberCount %s%s%s", rec.wave, n, now, rec.sizeExtra or 0,
      growth and string.format("growth x%.2f at level %s", factor, X.text.fmt(math.floor(avg * 10 + 0.5) / 10)) or "growth off",
      X.text.fmt(back), failed > 0 and (", " .. failed .. " added member(s) not fully written") or "",
      (wrote and back == now) and "" or (", MemberCount NOT written (wanted " .. now .. ")")))
    return now
  end

  -- RANDOM MODE: from the wave where the boss was chosen, the whole raid is the boss's clan ("you can't have goons from another boss
  -- clan"). At each wave seam, inside the wave hook, every member slot gets the CharacterID and the Otomo of the same slot taken
  -- from the boss faction's group in the raid table (read at start-up, X.prep.members): the same grade, the same wave (the
  -- target's last wave when it has fewer). Levels stay as the game set them. The array is not resized here (B.grow, before this, may have): the kinds are spread by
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
    local grade = R.raidGrade(group)   -- a raid of Pals has a grade too (a forced raid)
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
    if not mine or mine ~= theirs then
      return kept(string.format("%s has %s waves and %s has %s", tostring(group), tostring(mine or "?"), tgroup, tostring(theirs or "?")))
    end
    local was = rec.row
    if not G.setChosenRow(inc, row) then return kept("the row name could not be written") end
    rec.titleRow = row
    X.log(string.format("raid title turned to %s (row %s, was %s): the banner should name the boss's clan", tgroup, row, tostring(was)))
  end

  -- The last wave of a boss raid whose roll said boss, inside the hook that fires at the wave start: rewrite member 1 into the
  -- boss and raise the goons. `rec` is the raid's record (already marked placed). Never grows the array (B.grow does, before). The level comes from
  -- rec.pre (prepared outside any frame, refreshed at each wave before the last): nothing is worked out here, and a level
  -- that fell below the boss's minimum since the roll places no boss. Every way out settles the clan's counter once.
  -- picks: the alphas of this wave (a raid of Pals; bossId is then nil), written into the first slots. The clan's chance goes back
  -- to the start at the first write that works (B.settle, once per raid); a later alpha wave settles nothing.
  function B.place(inc, rec, bossId, group, key, picks)
    local firstTurn = not rec.bossWritten
    local function settle(placed) if firstTurn then B.settle(rec, placed) end end
    local pre = rec.pre
    if not pre then X.log("boss NOT placed: no boss level was prepared"); settle(false); return false end
    local alpha = picks and picks[1] or nil   -- an alpha raid: the alpha's own map level is its minimum
    local ids = { bossId }
    if picks then
      ids = {}
      for i, p in ipairs(picks) do ids[i] = p.id end
      bossId = ids[1]
    end
    local min = cfg.minBossLevel[bossId] or 0
    if picks then
      min = 0
      for _, p in ipairs(picks) do if p.level > min then min = p.level end end
    end
    -- A safety net: no flow reaches this today. The level never drops once prepared (B.prepareRaid keeps the higher reading) and
    -- the roll (B.eligibility) already refuses a level below the minimum; kept so a future change cannot place a
    -- boss below the minimum.
    if pre.level < min then
      X.log(string.format("boss NOT placed: the boss level %d is below the minimum %d of %s, the raid stays a normal one", pre.level, min, bossId))
      settle(false)
      return false
    end
    local n, why = G.memberCount(inc)
    if not n then X.log("boss NOT placed: " .. tostring(why)); settle(false); return false end
    if n < 1 then X.log("boss NOT placed: the member array is empty"); settle(false); return false end
    local level = picks and pre.escort or pre.level   -- an alpha comes at your level; a tower boss at the boss level
    for _, note in ipairs(pre.notes) do X.log("level note: " .. note) end
    X.log("boss level: " .. pre.text .. " (prepared at " .. (pre.wave == 0 and "the raid's start" or ("wave " .. pre.wave)) .. ", outside the spawn frame)")

    if picks then
      for _, p in ipairs(picks) do
        X.log(string.format("alpha raid: %s (%s, map level %d, spawner %s) leads wave %d of %s%s", p.id, p.name, p.level, p.spawner,
          rec.wave, tostring(rec.total or "?"), (rec.total and rec.wave < rec.total) and ("; the group has " .. rec.total .. " waves, wave " .. (rec.wave + 1) .. " still comes") or ""))
      end
    end
    -- one line per write: what the slot was, what was written and how each field went, what it is now ("boss AFTER write" is the
    -- phrase the log is searched for to prove a boss was placed). A wave with fewer members than alphas takes as many as it holds.
    local written = 0
    local count = math.min(#ids, n)
    if count < #ids then X.log(string.format("alphas: the wave holds %d member(s), %d of %d alpha(s) written", n, count, #ids)) end
    for slot = 1, count do
      local before = G.memberInfo(inc, slot)
      local ok, text = G.rewriteMember(inc, slot, ids[slot], level)
      local after = G.memberInfo(inc, slot)
      X.log(string.format("boss AFTER write: slot %d of %d members is %s/L%s (was %s/L%s; wrote %s/L%d/no: %s), the array still holds %s members",
        slot, n, after and after.id or "?", after and X.text.fmt(after.level) or "?", before and before.id or "?", before and X.text.fmt(before.level) or "?",
        ids[slot], level, text, tostring(G.memberCount(inc))))
      if ok then
        written = written + 1
        rec.bosses = rec.bosses or {}
        rec.bosses[#rec.bosses + 1] = { id = ids[slot], alpha = picks and picks[slot] or nil, dead = false }
      end
    end
    if written == 0 then settle(false); return false end

    settle(true)
    rec.bossWritten = true
    rec.bossId = rec.bossId or bossId
    rec.bossLevel = level
    X.stats.bosses = X.stats.bosses + written
    if X.dev then G.later(B.FOLLOW_MS, function() B.followUp(key, bossId) end) end   -- a probe: dev mode only
    if firstTurn then B.queueAnnounce(bossId, rec.bossFaction or rec.faction, alpha) end

    if cfg.raiseGoons then
      local levels = {}
      for slot = 2, n do
        local m = G.memberInfo(inc, slot)
        levels[slot] = m and m.level or nil
      end
      local plan = R.goonRaises(levels, n, pre.escort, count + 1)
      local done = 0
      for _, p in ipairs(plan) do
        if G.setMemberLevel(inc, p.slot, p.to) then done = done + 1 end
      end
      X.log(string.format("goons: %d of %d raised to %d (your level: the players and their strongest Pals), none lowered", done, math.max(n - count, 0), pre.escort))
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

  -- A probe, queued only in dev mode (X.dev): some seconds after the boss write, is the raid still there, how many of its
  -- members spawned, and does a character with the boss id (or any GYM_ id) exist? Log only, nothing is changed. It is the
  -- way to see a boss that never spawned as a raider; kept because several bosses were never seen live.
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
  -- entry: the boss that died, one of rec.bosses ({ id, alpha }); nil = the raid's first boss.
  function B.grantLoot(rec, bossPos, entry)
    entry = entry or (rec.bosses and rec.bosses[1]) or { id = rec.bossId, alpha = rec.alphaPick }
    local bossId = entry.id
    local alpha = entry.alpha ~= nil   -- an alpha's bonus is a second copy of its own map drop (the game gives the first)
    local plan = X.prep.lootPlan
    local kind = alpha and "alpha" or "boss"
    local drop
    if alpha then
      drop = R.dropFor(X.prep.alphaDrop, bossId, rec.bossLevel)
      if not drop then
        X.log("alpha died: no drop row of " .. tostring(bossId) .. " was read, nothing of Reprisal's to grant (the game's own drop stays)")
        return
      end
    elseif not plan or plan.lines == 0 then
      X.log(kind .. " died: the loot table is empty or was not loaded, nothing to grant")
      return
    end
    local pos, base
    local pre = rec.pre or {}   -- the base the level was read at: its id and last known position
    base = G.baseByGuid(G.bases(), pre.gid)
    if base and base.pos then pos = base.pos end
    pos = pos or pre.pos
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
      local rolled = R.boostLoot(alpha and R.rollDrop(drop, X.rng) or R.rollBracket(plan, bossId, bracket, X.rng), cfg.lootBonus)
      local allOk = e.state ~= nil
      local short, unread, landed, show = {}, 0, 0, {}
      if e.state then
        for _, r in ipairs(rolled) do
          local code, err, before, after = G.grant(e.state, r.item, r.count)
          if code ~= 0 then
            allOk = false
            X.log("loot grant failed for " .. r.item .. " x" .. r.count .. ": " .. (code and ("result code " .. tostring(code)) or tostring(err)))
          elseif before == nil or after == nil then
            unread = unread + 1
            show[#show + 1] = r
          elseif after - before == r.count then
            landed = landed + 1
            show[#show + 1] = r
          else
            -- the game said success, the inventory says otherwise: the receiver did not get it
            allOk = false
            short[#short + 1] = string.format("%s %d -> %d (+%d sent)", r.item, before, after, r.count)
          end
        end
      else
        X.log("loot: a receiver has no inventory object, nothing given to them")
      end
      X.log(string.format("loot receiver %d of %d%s: %s", i, #receivers, alpha and " (alpha)" or "", R.lootText(rolled)))
      if e.state then
        local check = string.format("loot check, receiver %d: %d of %d item(s) counted up by their amount in the inventory", i, landed, #rolled)
        if #short > 0 then check = check .. "; NOT in the inventory as sent: " .. table.concat(short, ", ") end
        if unread > 0 then check = check .. "; the count could not be read for " .. unread end
        X.log(check)
        -- the cards on the receiver's screen, one per item given, like the game's own raid reward; a card never decides the grant
        local sent, why = 0, nil
        for _, r in ipairs(show) do
          local ok, err = G.itemLog(e.state, r.item, r.count, 0.0)
          if ok then sent = sent + 1 else why = why or err end
        end
        X.log(string.format("loot shown, receiver %d: %d of %d card(s) sent to the screen%s", i, sent, #show,
          why and ("; NOT sent: " .. why) or ""))
      end
      if allOk then granted = granted + 1 else failed = failed + 1 end
    end
    X.stats.loots = X.stats.loots + 1
    X.log(string.format("loot granted%s: %s%s (boss level %s, %s) | %d receiving player(s), %d failed, %d connected player(s) not receiving",
      alpha and " (alpha)" or "", alpha and ("its own map drop again, drop row level " .. drop.level) or ("bracket " .. bracket),
      (cfg.lootBonus or 0) > 0 and (", loot bonus +" .. cfg.lootBonus .. "%") or "",
      X.text.fmt(rec.bossLevel), how, granted, failed, #all - #receivers))
  end

  -- what negotiator.lua shares with this file
  B.clanOrUnknown, B.drewText, B.copyGid = clanOrUnknown, drewText, copyGid

  X.boss = B
  return B
end
