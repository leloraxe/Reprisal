-- Reprisal: the negotiator (the visitor incident the game sends before a raid), the boss roll made when he stands, and the raised
-- cancel price. Loaded as `return function(X) ... end`, after boss.lua (it uses X.boss for the clan and the roll text).
-- No player name, id or address goes into a log line.
return function(X)
  local R, G, B = X.rules, X.game, X.boss
  local cfg = X.cfg
  local N = {}


  -- The negotiator is the visitor incident's own character (BP_PalIncidentInvaderVisitorNPC); his price is
  -- PalNegotiatorComponent.InvaderCancelCost, set by the component's own Setup() once every visitor has spawned
  -- (OnAllCharacterSpawned), so it is read and written only after that, from a queued poll that looks the visitor incident up
  -- again by its key (no game object is kept). The game sends him BEFORE his raid, and nothing readable while he stands tells the
  -- raid's kind or whether it will carry a boss (seen live 2026-12-05). So the boss roll of that raid is made HERE, when he
  -- stands and his price is set: the pre-roll (a plain value per base, preRolls[base key]). A hit raises his price; the raid that
  -- follows uses the pre-roll instead of a new draw (N.claimPreRoll at its start, N.takePreRoll when it decides). "off": he is
  -- sent away as soon as he stands.
  N.POLL_MS = 2000
  N.TRIES = 45
  N.DESTROY_MS = 1000
  N.TTL = 1800   -- seconds a pre-roll waits for its raid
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
  function N.visitorSeen(key, seam)
    local e = visitors[key]
    if not e then
      e = { key = key, at = X.now(), tries = 0 }
      visitors[key] = e
      capped(visitors, 16)
    end
    if X.dev then X.dev.visitorSeen(key, seam) end   -- dev only: a log line per seam
    if not e.watching then
      e.watching = true
      G.later(N.POLL_MS, function() N.watchVisitor(key) end)
    end
  end

  -- Queued poll: wait for the negotiator to stand (his pawn and component). "off": send him away. "on": wait for his price to be
  -- set, then make the pre-roll of his raid (once).
  function N.watchVisitor(key)
    local e = visitors[key]
    if not e or e.done then return end
    e.tries = e.tries + 1
    local function again(why)
      if e.tries >= N.TRIES then
        e.done = true
        X.log("negotiator not handled: " .. tostring(why) .. " (" .. e.tries .. " tries)")
        return
      end
      G.later(N.POLL_MS, function() N.watchVisitor(key) end)
    end
    local inc = G.incidentByKey(key)
    if not inc then e.done = true; return end
    local nz, why = G.negotiatorOf(inc)
    if not nz then return again(why) end
    local base = G.targetBase(inc, G.bases())
    e.baseKey, e.baseIndex = base and base.gid and G.guidKey(base.gid) or nil, base and base.index or nil
    if not e.found then
      e.found = true
      if X.dev then X.dev.negotiatorFound(baseText(e), e.tries, nz) end   -- dev only: a log line
    end
    if R.negotiatorLeaves(cfg.negotiator) then e.done = true; return N.dismissNegotiator(e, inc, nz) end
    local cost = G.readNum(nz.comp, "InvaderCancelCost")
    if not (cost and cost > 0) then return again("his price is not set yet") end
    e.done = true
    N.preRoll(e, base, nz)
  end

  function N.dismissNegotiator(e, inc, nz)
    local okF, errF = G.finishIncident(inc)
    local actor = nz.actor
    local who = string.format("negotiator at base %s sent away (negotiator = \"%s\")", baseText(e), cfg.negotiator)
    G.later(N.DESTROY_MS, function()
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
  function N.preRoll(e, base, nz)
    X.world.sync()   -- the world's own chance and price percent, as the raid's preparation does (once per world, a no-op after)
    if not e.baseKey then X.log("boss raid not foreseen: the negotiator's base could not be found"); return end
    local g, gwhy = G.baseGroup(base.model)
    local clan = B.clanOrUnknown(g and R.clanKey(B.copyGid(g)), "the negotiator's clan", gwhy or "the guild id is not four numbers")
    local step = X.chance.step(clan)
    local chance = R.chanceAt(cfg, step)
    local hit, draw = R.roll(chance, X.rng)
    local pre = { at = X.now(), hit = hit, draw = draw, chance = chance, step = step, clan = clan, used = false }
    preRolls[e.baseKey] = pre
    capped(preRolls, 32)
    local drew = draw and B.drewText(draw, chance) or string.format("no draw, the chance (%s) decides alone", X.chance.percent(step))
    if hit then
      X.log(string.format("boss raid foreseen at base %s: %s; %s", baseText(e), drew, N.raisePrice(nz)))
    else
      X.log(string.format("no boss foreseen at base %s: %s", baseText(e), drew))
    end
  end

  -- The boss raid's price: the game's own, multiplied once (floor(old * percent / 100)), read back. Returns the end of the log line.
  function N.raisePrice(nz)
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
  function N.claimPreRoll(rec)
    if rec.preClaimed or not (rec.pre and rec.pre.gid) then return end
    rec.preClaimed = true
    local p = preRolls[G.guidKey(rec.pre.gid)]
    if p and not p.claimed and rec.startedAt and p.at <= rec.startedAt then
      p.claimed = true
      rec.preRoll = p
    end
  end

  -- B.decide, pure: the pre-roll claimed by this raid, once, while it is not older than N.TTL; nil: the raid rolls itself.
  function N.takePreRoll(rec)
    local p = rec.preRoll
    if not p or p.used or X.now() - p.at > N.TTL then return nil end
    p.used = true
    return p
  end

  X.negotiator = N
  return N
end
