-- The raiders that fight back (config.fightBack, src/fight.lua), on the mock loader: a hit on one marching raider wakes the whole
-- wave, from a queued task. Needs REPRISAL_MOD and REPRISAL_TEST_TMP. Run under lua5.4 and lua.
local here = debug.getinfo(1, "S").source:gsub("^@", ""):match("^(.*)/[^/]*$") or "."
package.path = here .. "/?.lua;" .. package.path
local T = require("lib")
local M = require("mock")
local mod = assert(os.getenv("REPRISAL_MOD"), "REPRISAL_MOD not set")

local function cfgSource(extra)
  local f = assert(io.open(mod .. "/config.lua", "r"))
  local text = f:read("a")
  f:close()
  return "local cfg = (function()\n" .. text .. "\nend)()\ncfg.chanceStart = 1.0\ncfg.minBossLevel = {}\ncfg.bossChoice = \"faction\"\n" .. (extra or "") .. "\nreturn cfg\n"
end

local NINJA = "139"   -- wave-1 row of Invader_Group_NPC_Grade3_Ninja
local GROUP = "Invader_Group_NPC_Grade3_Ninja"

local function world(opts)
  local w = M.newWorld(opts)
  w.addBase({ level = 22, pos = { x = 0.0, y = 0.0, z = 0.0 }, workers = { 43, 43, 43, 43, 43, 43, 43, 43, 43, 43 } })
  w.addPlayer({ level = 43, pos = { x = 1000.0, y = 1000.0, z = 0.0 } })
  return w
end

-- A game array of objects (what the test needs of a TArray: its length and its 1-based items).
local function arr(items)
  return setmetatable({}, { __len = function() return #items end, __index = function(_, k) if type(k) == "number" then return items[k] end end })
end

local function dead(class)
  local o = M.newObject(class, {})
  rawset(o, "_alive", false)
  return o
end

-- The AI action component's class, the calls the raiders record, and the raiders themselves.
-- kind: "march" (the current action is BP_AIAction_invader_March_C), "combat" (already fighting), "failing" (a march whose
-- StartCombatMode raises), "gone" (a controller that is no longer valid).
local function setup(w)
  local S = { calls = {}, items = {}, raiders = {} }
  S.class = M.newObject("Class", {})
  w.paths["/Script/Pal.PalAIActionComponent"] = S.class
  -- o (optional): switch (the current action follows the calls: combat after StartCombatMode, the march after a march call;
  -- without it the action never changes), goal (MarchGoalPosition, {X,Y,Z}), pos (where the pawn stands, {X,Y,Z}; S.pos[name]
  -- moves it), pal (the Pals' controller class, whose march call is spelt StartMartch), noMarch (the march call raises).
  S.pos = {}
  function S.raider(kind, name, o)
    o = o or {}
    local ctl
    local state = "start"
    local act = M.newObject(kind == "combat" and "BP_AIAction_NPC_Combat_Gun_Invader_C" or "BP_AIAction_invader_March_C", {
      StartCombatMode = function()
        S.calls[#S.calls + 1] = { what = "combat", ctl = name, inFrame = M.inFrame == true }
        if kind == "failing" then error("StartCombatMode raised") end
        if o.switch then state = "combat" end
      end,
      OnInvaderArrived = function() S.calls[#S.calls + 1] = { what = "arrived", ctl = name, inFrame = M.inFrame == true } end,
      MarchGoalPosition = o.goal,
    })
    local fighting = M.newObject("BP_AIAction_NPC_Combat_Gun_Invader_C", {})
    local comp = M.newObject("PalAIActionComponent", { GetCurrentAction_BP = function() if state == "combat" then return fighting end; return act end })
    S.pos[name] = o.pos
    local pawn = M.newObject("PalCharacter", { K2_GetActorLocation = function() return S.pos[name] end })
    local function march(_, goal)
      S.calls[#S.calls + 1] = { what = "march", ctl = name, goal = goal, inFrame = M.inFrame == true }
      if o.noMarch then error("march raised") end
      if o.switch then state = "march" end
    end
    ctl = M.newObject(o.pal and "BP_MonsterAIController_Invader_C" or "BP_NPCAIController_Invader_C", {
      GetComponentByClass = function(_, cls) if cls == S.class then return comp end; return dead("Component") end,
      StopMovement = function() S.calls[#S.calls + 1] = { what = "stop", ctl = name, inFrame = M.inFrame == true } end,
      K2_GetPawn = function() return pawn end,
      StartMarch = (not o.pal) and march or nil,
      StartMartch = o.pal and march or nil,
    })
    if kind == "gone" then rawset(ctl, "_alive", false) end
    S.raiders[name] = ctl
    S.items[#S.items + 1] = ctl
    return ctl
  end
  -- the raid's MemberController array, as the game fills it
  function S.attach(inc) rawget(inc, "_p").MemberController = arr(S.items) end
  -- the damage-reaction component of a controller, with its owner: what the hook gets as its context
  function S.comp(ctl) return M.newObject("BP_AIADamageReaction_C", { GetOwner = function() return ctl end }) end
  function S.hit(h, name) return h.fire(M.HIT_PATH, S.comp(S.raiders[name])) end
  function S.count(what, name)
    local n = 0
    for _, c in ipairs(S.calls) do if c.what == what and (name == nil or c.ctl == name) then n = n + 1 end end
    return n
  end
  return S
end

-- a raid of 5 raiders with its controllers; names r1..rN, kinds given in order
local function raidWith(w, h, kinds, o)
  o = o or {}
  local S = setup(w)
  local inc = w.newIncident({ row = NINJA, members = M.crowd(#kinds), invaderType = o.invaderType })
  if o.wave then M.refill(inc, M.crowd(#kinds)); h.wave(inc) end
  for i, k in ipairs(kinds) do S.raider(k, "r" .. i) end
  S.attach(inc)
  return S, inc
end

T.test("FB a world's own settings: Off over config.lua's On leaves raiders as the game made them; On over Off sets the hook at its raid", function()
  local F = require("flow_lib")
  local w = F.withWorld(world(), F.WORLD_ID)
  local h = M.boot({ world = w, prepare = F.writeIni(F.iniOf(F.WORLD_ID, { "fightBack=0" })) })
  local S = raidWith(w, h, { "march", "march" }, { wave = true })
  M.runOnce()                                                  -- the raid's preparation reads the world's settings
  T.contains(h.logText(), "raiders fight back Off")
  S.hit(h, "r1"); M.runOnce()
  T.eq(#S.calls, 0, "the world turned it off: nothing is called")
  local w2 = F.withWorld(world(), F.WORLD_ID)
  local h2 = M.boot({ world = w2, config = cfgSource("cfg.fightBack = false"), prepare = F.writeIni(F.iniOf(F.WORLD_ID, { "fightBack=1" })) })
  T.eq(#M.hookRegs, 3, "config.lua has it off: the three raid hooks only at start")
  local S2 = raidWith(w2, h2, { "march", "march" }, { wave = true })
  M.runOnce()
  T.eq(#M.hookRegs, 4, "the world turned it on: the damage hook is set at its raid's preparation")
  T.truthy(w2.hooks[M.HIT_PATH], "on the damage function")
  T.eq(#h2.linesWith("hook hit registered"), 1)
  S2.hit(h2, "r1"); M.runOnce()
  T.eq(#S2.calls, 4, "two raiders, two calls each")
  local again = raidWith(w2, h2, { "march" }, { wave = true }); M.runOnce()
  T.eq(#M.hookRegs, 4, "set once")
  local w3 = F.withWorld(world(), F.WORLD_ID)
  local h3 = M.boot({ world = w3, prepare = F.writeIni(F.iniOf(F.WORLD_ID, { "fightBack=1" })) })
  T.eq(#M.hookRegs, 4, "config.lua has it on: four hooks at start")
  raidWith(w3, h3, { "march" }, { wave = true }); M.runOnce()
  T.eq(#M.hookRegs, 4, "a world that agrees with config.lua sets nothing more")
  T.eq(#h3.linesWith("hook hit registered"), 1)
  T.eq(#M.forbidden, 0)
end)

T.test("FB one hit on a marching raider wakes the whole wave: stop, then combat, once each, from a queued task", function()
  local w = world()
  local h = M.boot({ world = w })
  local S, inc = raidWith(w, h, { "march", "march", "march", "march" }, { wave = true })
  S.hit(h, "r2")
  T.eq(#S.calls, 0, "nothing is called inside the hook frame")
  M.runOnce()
  T.eq(#S.calls, 8, "four raiders, two calls each")
  for i = 1, 4 do
    T.eq(S.count("stop", "r" .. i), 1, "r" .. i .. " stopped once")
    T.eq(S.count("combat", "r" .. i), 1, "r" .. i .. " started its combat mode once")
  end
  for i = 1, #S.calls do
    T.falsy(S.calls[i].inFrame, "called from a queued task")
    if S.calls[i].what == "combat" then
      T.eq(S.calls[i - 1].what, "stop", "the controller stops before the combat starts")
      T.eq(S.calls[i - 1].ctl, S.calls[i].ctl)
    end
  end
  T.eq(S.count("arrived"), 0, "the arrival call is never made")
  T.eq(#h.linesWith("fight back: wave 1 of " .. GROUP .. " woke on a hit: 4 of 4 raiders turned to fight"), 1)
  T.eq(#M.forbidden, 0)
end)

T.test("FB only the marching raiders turn: one already fighting, one gone, are left alone", function()
  local w = world()
  local h = M.boot({ world = w })
  local S = raidWith(w, h, { "march", "combat", "march", "gone", "march" })
  S.hit(h, "r3")
  M.runOnce()
  T.eq(S.count("combat"), 3)
  T.eq(S.count("combat", "r2"), 0, "the raider that fights already is not touched")
  T.eq(S.count("stop", "r2"), 0)
  T.eq(S.count("combat", "r4"), 0, "a controller that is gone is not touched")
  T.eq(#h.linesWith("fight back: wave ? of " .. GROUP .. " woke on a hit: 3 of 4 raiders turned to fight"), 1, "four controllers are valid, three marched")
end)

T.test("FB a hit on a raider that is not marching wakes nothing, even when the others march", function()
  local w = world()
  local h = M.boot({ world = w })
  local S = raidWith(w, h, { "march", "combat", "march" })
  S.hit(h, "r2")
  M.runOnce()
  T.eq(#S.calls, 0)
  T.eq(#h.linesWith("fight back"), 0)
end)

T.test("FB once per raider: a second hit does nothing new, a raider that comes later is woken by the next hit", function()
  local w = world()
  local h = M.boot({ world = w })
  local S, inc = raidWith(w, h, { "march", "march", "march" }, { wave = true })
  S.hit(h, "r1"); M.runOnce()
  T.eq(#S.calls, 6)
  S.hit(h, "r2"); S.hit(h, "r1"); M.runOnce()   -- the mock leaves every action on the march: only the memory stops a second wake
  T.eq(#S.calls, 6, "a second hit calls nothing")
  T.eq(#h.linesWith("fight back"), 1)
  S.raider("march", "r4"); S.attach(inc)         -- a raider that spawns after the wake, same wave
  S.hit(h, "r4"); M.runOnce()
  T.eq(#S.calls, 8, "the new raider only")
  T.eq(S.count("combat", "r4"), 1)
  T.eq(S.count("combat", "r1"), 1)
  T.eq(#h.linesWith("woke on a hit: 1 of 4 raiders"), 1)
end)

T.test("FB back to the base: a woken raider with no player within 80 m for five looks (10 s) marches to its goal again; one near a player keeps fighting", function()
  local w = world()   -- the player stands at (1000, 1000)
  local h = M.boot({ world = w })
  local S = setup(w)
  local inc = w.newIncident({ row = NINJA, members = M.crowd(3) })
  M.refill(inc, M.crowd(3)); h.wave(inc)
  local goal = { X = 10.0, Y = 20.0, Z = 30.0 }
  S.raider("march", "far", { switch = true, goal = goal, pos = { X = 50000.0, Y = 0.0, Z = 0.0 } })
  S.raider("march", "near", { switch = true, goal = goal, pos = { X = 7000.0, Y = 1000.0, Z = 0.0 } })   -- 60 m from the player: near
  S.raider("march", "pal", { switch = true, goal = goal, pos = { X = 0.0, Y = 60000.0, Z = 0.0 }, pal = true })
  S.attach(inc)
  S.hit(h, "near"); M.runOnce()
  T.eq(S.count("combat"), 3, "the wave fights")
  for _ = 1, 4 do M.runOnce() end   -- four looks: the far ones count four looks away
  T.eq(S.count("march"), 0, "not after four looks")
  M.runOnce()   -- the fifth look
  T.eq(S.count("march", "far"), 1); T.eq(S.count("march", "pal"), 1, "the Pals' controller by its own spelling")
  T.eq(S.count("march", "near"), 0, "a raider near the player keeps fighting")
  for _, c in ipairs(S.calls) do
    if c.what == "march" then
      T.falsy(c.inFrame)
      T.eq(c.goal.X, 10.0); T.eq(c.goal.Y, 20.0); T.eq(c.goal.Z, 30.0)
    end
  end
  T.eq(#h.linesWith("fight back: 2 raider(s) of wave 1 went back to the base: no player within 80 m of them for 10 s"), 1)
  -- a later hit wakes the one sent back again; the near one is still woken, so it is not turned twice
  S.hit(h, "far"); M.runOnce()
  T.eq(S.count("combat", "far"), 2, "woken again after its march")
  T.eq(S.count("combat", "near"), 1)
  -- the player walks away from the near one: it goes back too
  S.pos.near = { X = -90000.0, Y = 0.0, Z = 0.0 }
  for _ = 1, 6 do M.runOnce() end
  T.eq(S.count("march", "near"), 1)
  T.eq(#M.forbidden, 0)
end)

T.test("FB back to the base: a march call that raises is said once and leaves the raider; a new wave ends the looks", function()
  local w = world()
  local h = M.boot({ world = w })
  local S = setup(w)
  local inc = w.newIncident({ row = NINJA, members = M.crowd(2) })
  M.refill(inc, M.crowd(2)); h.wave(inc)
  S.raider("march", "a", { switch = true, goal = { X = 0.0, Y = 0.0, Z = 0.0 }, pos = { X = 90000.0, Y = 0.0, Z = 0.0 }, noMarch = true })
  S.attach(inc)
  S.hit(h, "a"); for _ = 1, 6 do M.runOnce() end
  T.eq(S.count("march", "a"), 1)
  T.contains(h.logText(), "fight back: 1 raider(s) could not be sent back, they stay: StartMarch raised")
  M.runOnce(); M.runOnce()
  T.eq(S.count("march", "a"), 1, "not tried again")
  -- a raider woken in wave 1, then wave 2 comes: no look sends a wave-1 entry anywhere
  local S2 = setup(w)
  local inc2 = w.newIncident({ row = NINJA, members = M.crowd(2), name = "Second" })
  M.refill(inc2, M.crowd(2)); h.wave(inc2)
  S2.raider("march", "b", { switch = true, goal = { X = 0.0, Y = 0.0, Z = 0.0 }, pos = { X = 90000.0, Y = 0.0, Z = 0.0 } })
  S2.attach(inc2)
  S2.hit(h, "b"); M.runOnce()
  M.refill(inc2, M.crowd(2)); h.wave(inc2)   -- wave 2 (the refill runs the first look)
  for _ = 1, 6 do M.runOnce() end
  T.eq(S2.count("march", "b"), 0, "a wave-1 raider is not sent back once wave 2 started")
end)

T.test("FB a burst of hits on one raider queues one task", function()
  local w = world()
  local h = M.boot({ world = w })
  local S = raidWith(w, h, { "march", "march" })
  local before = #M.once
  for _ = 1, 5 do S.hit(h, "r1") end
  T.eq(#M.once - before, 1, "one queued task for five hits")
  M.runOnce()
  T.eq(S.count("combat"), 2)
  S.hit(h, "r1")
  T.eq(#M.once, 1, "the raider can queue again once its task has run")
  M.runOnce()
end)

T.test("FB a negotiator's visit, and a controller of no raid, are never touched", function()
  local w = world()
  local h = M.boot({ world = w })
  local S, inc = raidWith(w, h, { "march", "march" }, { invaderType = 2 })   -- a visitor incident that holds marching controllers
  S.hit(h, "r1"); M.runOnce()
  T.eq(#S.calls, 0, "InvaderType 2 is not a raid")
  T.eq(#h.linesWith("fight back"), 0)
  local lone = setup(w)
  lone.raider("march", "x1")
  lone.hit(h, "x1"); M.runOnce()
  T.eq(#lone.calls, 0, "a marching controller that no raid holds")
  T.eq(#M.forbidden, 0)
end)

T.test("FB nothing is called or read in the hook frame beyond the owner", function()
  local w = world()
  local h = M.boot({ world = w })
  local S, inc = raidWith(w, h, { "march", "march", "march" }, { wave = true })
  M.watch({ "MemberController", "InvaderType", "GetComponentByClass", "StopMovement", "GetCurrentAction_BP", "StartCombatMode", "ChosenInvaderDataRowName" })
  S.hit(h, "r1")
  T.eq(#M.watchHits, 0, "no read of the incident or the action in the frame")
  T.eq(#S.calls, 0)
  M.runOnce()
  T.truthy(#M.watchHits > 0, "the queued task reads them")
  M.unwatch()
  T.eq(S.count("combat"), 3)
end)

T.test("FB a call that fails does not stop the wave, is not counted, and is tried again at the next hit", function()
  local w = world()
  local h = M.boot({ world = w })
  local S = raidWith(w, h, { "march", "failing", "march" })
  S.hit(h, "r1"); M.runOnce()
  T.eq(S.count("combat", "r1"), 1); T.eq(S.count("combat", "r3"), 1)
  T.eq(S.count("combat", "r2"), 1, "it was tried")
  T.eq(#h.linesWith("woke on a hit: 2 of 3 raiders"), 1)
  S.hit(h, "r3"); M.runOnce()   -- r3 was woken, but the mock leaves it on the march: the next hit of the wave tries the raider that failed again
  T.eq(S.count("combat", "r2"), 2, "the raider that failed is tried again at the next hit")
  T.eq(S.count("combat", "r1"), 1); T.eq(S.count("combat", "r3"), 1, "a woken raider is never woken twice")
  T.eq(#h.linesWith("woke on a hit"), 1, "nothing woke, nothing is said")
end)

T.test("FB a controller that cannot be read or is gone by the time of the task does nothing and breaks nothing", function()
  local w = world()
  local h = M.boot({ world = w })
  local S = raidWith(w, h, { "march", "march" })
  local before = #M.once
  h.fire(M.HIT_PATH, M.newObject("BP_AIADamageReaction_C", { GetOwner = function() return dead("Controller") end }))
  h.fire(M.HIT_PATH, M.newObject("BP_AIADamageReaction_C", { GetOwner = function() error("no owner") end }))
  T.eq(#M.once, before, "no task for an owner that cannot be read")
  S.hit(h, "r1")
  rawset(S.raiders.r1, "_alive", false)
  M.runOnce()
  T.eq(#S.calls, 0)
  T.eq(#h.linesWith("callback error"), 0)
end)

T.test("FB fightBack = false is the game's own behaviour: no hook is set, nothing is called, the config line says so", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource("cfg.fightBack = false") })
  T.eq(#M.hookRegs, 3, "the three raid hooks only")
  T.falsy(w.hooks[M.HIT_PATH], "the damage hook is not registered")
  T.eq(#h.linesWith("fightBack=false"), 1)
  T.eq(#h.linesWith("hook hit"), 0)
  local S = raidWith(w, h, { "march", "march" })
  T.eq(#M.once, 0)
  T.contains(h.logText(), "start-up finished")
end)

T.test("FB fightBack is on by default, said on the config line; a value that is not true or false is refused with a note", function()
  local w = world()
  local h = M.boot({ world = w })
  T.eq(#h.linesWith("fightBack=true"), 1)
  T.eq(#h.linesWith("hook hit registered (script, flags 0x820000)"), 1)
  T.eq(#M.hookRegs, 4)
  local h2 = M.boot({ world = world(), config = cfgSource("cfg.fightBack = 'yes'") })
  T.eq(#h2.linesWith("config fightBack must be true or false, using true"), 1)
  T.eq(#h2.linesWith("fightBack=true"), 1)
  local R = dofile(mod .. "/src/rules.lua")
  local c1, n1 = R.checkConfig({})
  T.eq(c1.fightBack, true); T.eq(#n1, 0)
  local c2, n2 = R.checkConfig({ fightBack = false })
  T.eq(c2.fightBack, false); T.eq(#n2, 0)
  local c3, n3 = R.checkConfig({ fightBack = 0 })
  T.eq(c3.fightBack, true); T.eq(#n3, 1)
end)

T.test("FB the hit hook is never a native function: refused, said, and the other hooks stay", function()
  local w = world({ functions = false })
  for _, p in ipairs({ M.INIT_PATH, M.WAVE_PATH, M.DEAD_PATH }) do w.addFunction(p, 0x820000) end
  w.addFunction(M.HIT_PATH, 0x400)
  local h = M.boot({ world = w })
  T.eq(#M.hookRegs, 3)
  T.falsy(w.hooks[M.HIT_PATH])
  T.eq(#h.linesWith("hook hit NOT registered: the game says this function is native"), 1)
  local S = raidWith(w, h, { "march" })
  T.eq(#S.calls, 0)
end)

T.test("FB the hit hook waits for its function to load, like the others", function()
  local w = world({ functions = false })
  for _, p in ipairs({ M.INIT_PATH, M.WAVE_PATH, M.DEAD_PATH }) do w.addFunction(p, 0x820000) end
  local h = M.boot({ world = w })
  T.eq(#M.hookRegs, 3)
  T.contains(h.logText(), "hook hit pending: the function is not loaded yet")
  w.addFunction(M.HIT_PATH, 0x820000)
  for _ = 1, 3 do M.runOnce() end
  T.eq(#M.hookRegs, 4); T.eq(M.registerFailures, 0)
  T.eq(M.hookRegs[4], M.HIT_PATH)
end)

T.finish("test_fight")
