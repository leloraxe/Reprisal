-- Reprisal: the raiders that fight back. Loaded as `return function(X) ... end`.
-- In the game as it ships, a raider marching to its goal spot ignores being hit and only fights once it arrives (the march action
-- checks nothing but its distance to the goal). When one raider of a raid is hit while it marches, the whole wave stops and fights:
-- every member of that incident whose current action is the march gets controller:StopMovement() then march:StartCombatMode(), the two
-- calls the game makes on arrival, without its OnInvaderArrived. Once per raider. A negotiator's visit is never touched.
-- The hook frame (F.onHit) only names the controller and queues a task; every read of the game happens in the task (F.run).
-- Nothing here keeps a game object between two callbacks: the plain addresses of the controllers waiting for their task, and
-- the plain keys of the raiders already woken.
-- Seen live 2026-12-06: a raider woken this way stays where it was hit (it climbs a cliff and shoots from there) when the
-- player walks away. So each woken raider is looked at again every F.CHECK_MS: once no player has stood within F.NEAR_CM of it
-- for F.AWAY_LOOKS looks in a row, it is sent back to its march (G.march, the game's own march starter) towards the goal it had,
-- and a later hit can wake it again (PK, 2026-12-06: "return to the base").
return function(X)
  local G, B, R = X.game, X.boss, X.rules
  local F = {}
  -- PK, 2026-12-06: 80 m and 10 s (30 m sent back raiders shot from farther away mid-fight): a look every 2 s, five in a row
  F.CHECK_MS, F.NEAR_CM, F.AWAY_LOOKS = 2000, 8000, 5

  -- incident key -> { wave, n, list = member index -> { addr, goal, away, k } }: plain values only
  local back = {}
  local looking = {}   -- incident key -> true while its look is queued

  local pending = {}              -- address of a controller whose task is queued -> true
  local woken, wokenCount = {}, 0 -- "<incident key>#<wave>#<member index>" -> true

  -- The hook frame: `comp` is the damage-reaction component that was hit (the hook's context). Cheap: its owner, an address, a queued task.
  function F.onHit(comp)
    local ctl = G.ownerOf(comp)
    if not ctl then return end
    local addr = G.address(ctl)
    if not addr or pending[addr] then return end   -- a burst of hits on one raider queues one task
    pending[addr] = true
    if not G.later(B.DEFER_MS, function()
      pending[addr] = nil
      F.run(ctl)
    end) then
      pending[addr] = nil
    end
  end

  -- The raid that holds this controller among its members: the incident and its member list; nil when it is none.
  -- A negotiator's visit (InvaderType ~= 1) is never a raid.
  local function raidOf(ctl)
    local want = G.address(ctl)
    if not want then return nil end
    for _, inc in ipairs(G.incidents()) do
      if G.isInvaderIncident(inc) and G.readNum(inc, "InvaderType") == 1 then
        local list = G.memberControllers(inc)
        if list then
          for _, m in ipairs(list) do
            if G.address(m.ctl) == want then return inc, list end
          end
        end
      end
    end
    return nil
  end

  local function remember(k)
    if wokenCount > 4000 then woken, wokenCount = {}, 0 end
    woken[k] = true
    wokenCount = wokenCount + 1
  end

  -- The queued task, on the game thread: wake the wave of the raider that was hit, when that raider is marching.
  function F.run(ctl)
    if not G.valid(ctl) then return end
    if not G.marchAction(ctl) then return end   -- not marching (fighting already, or not a raider at all): nothing to do
    local inc, list = raidOf(ctl)
    if not inc then return end
    local key = G.incidentKey(inc)
    if not key then return end
    local rec = X.tracker and X.tracker:get(key) or nil
    local wave = rec and rec.wave or "?"
    local base = key .. "#" .. tostring(wave) .. "#"
    local turned = 0   -- a raider woken already is skipped below: a second hit finds none to turn and says nothing
    local b = back[key]
    if not b or b.wave ~= wave then
      b = { wave = wave, n = 0, list = {} }
      back[key] = b
    end
    for _, m in ipairs(list) do
      local k = base .. m.index
      if not woken[k] then
        local act = G.marchAction(m.ctl)
        local goal = act and G.marchGoal(act)
        if act and G.fight(m.ctl, act) then
          remember(k)
          turned = turned + 1
          local addr = G.address(m.ctl)
          if goal and addr and not b.list[m.index] then
            b.list[m.index] = { addr = addr, goal = goal, away = 0, k = k }
            b.n = b.n + 1
          end
        end
      end
    end
    if b.n > 0 then F.lookLater(key) end
    if turned == 0 then return end
    local group = G.rowGroup(G.readStr(inc, "ChosenInvaderDataRowName"))
    X.log(string.format("fight back: wave %s of %s woke on a hit: %d of %d raiders turned to fight", tostring(wave), group or "?", turned, #list))
  end

  function F.lookLater(key)
    if looking[key] then return end
    looking[key] = true
    if not G.later(F.CHECK_MS, function() F.look(key) end) then looking[key] = nil end
  end

  -- The look at a raid's woken raiders, on the game thread. A raider dead, replaced or marching again leaves the list; one with
  -- no player near for F.AWAY_LOOKS looks goes back to its march. A new wave, or the raid's end, ends the list.
  function F.look(key)
    looking[key] = nil
    local b = back[key]
    if not b or b.n == 0 then back[key] = nil; return end
    local inc = G.incidentByKey(key)
    local rec = X.tracker and X.tracker:get(key) or nil
    if not inc or (rec and rec.wave ~= b.wave) then back[key] = nil; return end
    local byIndex = {}
    for _, m in ipairs(G.memberControllers(inc) or {}) do byIndex[m.index] = m.ctl end
    local players = {}
    for _, e in ipairs(G.players()) do if e.pos then players[#players + 1] = e.pos end end
    local sent, failed, firstWhy = 0, 0, nil
    local function drop(index) b.list[index] = nil; b.n = b.n - 1 end
    for index, e in pairs(b.list) do
      local ctl = byIndex[index]
      if not ctl or G.address(ctl) ~= e.addr or G.marchAction(ctl) then
        drop(index)
      else
        local pos = G.actorPos(G.pawnOf(ctl))
        local near = pos == nil   -- a raider whose place cannot be read is left as it is
        for _, p in ipairs(players) do
          if near then break end
          if R.within(p, pos, F.NEAR_CM) then near = true end
        end
        e.away = near and 0 or (e.away + 1)
        if e.away >= F.AWAY_LOOKS then
          local ok, why = G.march(ctl, e.goal)
          if ok then sent = sent + 1; woken[e.k] = nil else failed = failed + 1; firstWhy = firstWhy or why end
          drop(index)
        end
      end
    end
    if sent > 0 then
      X.log(string.format("fight back: %d raider(s) of wave %s went back to the base: no player within %d m of them for %d s", sent,
        tostring(b.wave), F.NEAR_CM // 100, F.AWAY_LOOKS * F.CHECK_MS // 1000))
    end
    if failed > 0 then X.log(string.format("fight back: %d raider(s) could not be sent back, they stay: %s", failed, tostring(firstWhy))) end
    if b.n > 0 then F.lookLater(key) else back[key] = nil end
  end

  X.fight = F
  return F
end
