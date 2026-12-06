-- Reprisal: the raiders that fight back. Loaded as `return function(X) ... end`.
-- In the game as it ships, a raider marching to its goal spot ignores being hit and only fights once it arrives (the march action
-- checks nothing but its distance to the goal). When one raider of a raid is hit while it marches, the whole wave stops and fights:
-- every member of that incident whose current action is the march gets controller:StopMovement() then march:StartCombatMode(), the two
-- calls the game makes on arrival, without its OnInvaderArrived. Once per raider. A negotiator's visit is never touched.
-- The hook frame (F.onHit) only names the controller and queues a task; every read of the game happens in the task (F.run).
-- Nothing here keeps a game object between two callbacks: the plain addresses of the controllers waiting for their task, and
-- the plain keys of the raiders already woken.
return function(X)
  local G, B = X.game, X.boss
  local F = {}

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
    for _, m in ipairs(list) do
      local k = base .. m.index
      if not woken[k] then
        local act = G.marchAction(m.ctl)
        if act and G.fight(m.ctl, act) then
          remember(k)
          turned = turned + 1
        end
      end
    end
    if turned == 0 then return end
    local group = G.rowGroup(G.readStr(inc, "ChosenInvaderDataRowName"))
    X.log(string.format("fight back: wave %s of %s woke on a hit: %d of %d raiders turned to fight", tostring(wave), group or "?", turned, #list))
  end

  X.fight = F
  return F
end
