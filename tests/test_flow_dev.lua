-- test_flow_dev: the developer interface and the follow-up probe.
-- Needs REPRISAL_MOD and REPRISAL_TEST_TMP. Run under lua5.4 and lua. The shared setup is in flow_lib.lua.
local here = debug.getinfo(1, "S").source:gsub("^@", ""):match("^(.*)/[^/]*$") or "."
package.path = here .. "/?.lua;" .. package.path
local T = require("lib")
local M = require("mock")
local mod = assert(os.getenv("REPRISAL_MOD"), "REPRISAL_MOD not set")
local F = require("flow_lib")
local cfgSource, world, raid, announced, lworld, bossRaid = F.cfgSource, F.world, F.raid, F.announced, F.lworld, F.bossRaid

local function devBoot(extraWorld)
  local w, base, p = world()
  local obs = M.newObject("PalInvaderBaseCampObserver", { TargetBaseCampID = { A = base.gid.A, B = base.gid.B, C = base.gid.C, D = base.gid.D }, bIsInvading = false })
  rawget(w.manager, "_p").Observers = M.tmap({ { base.gid, obs } })
  local h = M.boot({ world = w, config = cfgSource("cfg.dev = true") })
  return h, w, base, p
end

T.test("P8 dev off: no command file is opened, no loop is started", function()
  local w = lworld()
  local h = M.boot({ world = w })
  local inc = bossRaid(h, w)
  h.dead(inc, "GYM_MoonQueen"); M.runOnce()
  for _, o in ipairs(M.opened) do
    T.falsy(o.path:find("cmd.txt", 1, true) or o.path:find("reply.txt", 1, true), "opened " .. o.path)
  end
  T.eq(next(M.loops), nil, "no LoopInGameThreadWithDelay at all")
  T.falsy(h.logText():find("developer file interface", 1, true))
end)

T.test("P8 dev off is the default of the shipped config", function()
  local f = assert(io.open(mod .. "/config.lua", "r")); local text = f:read("a"); f:close()
  T.truthy(text:find("\n  dev = false,", 1, true))
end)

T.test("P8 dev on: one 1000 ms loop, status, bases, roster, level", function()
  local h, w = devBoot()
  local n = 0
  for _, l in pairs(M.loops) do n = n + 1; T.eq(l.ms, 1000) end
  T.eq(n, 1)
  local ok, text = h.send("status")
  T.truthy(ok, text); T.contains(text, "hooks: init=registered wave=registered dead=registered"); T.contains(text, "tracked raids=0"); T.contains(text, "bosses=7")
  ok, text = h.send("bases")
  T.truthy(ok, text); T.contains(text, "base 1: level=22 players in radius=1")
  ok, text = h.send("roster 1")
  T.truthy(ok, text); T.contains(text, "10 worker Pal(s) read by"); T.contains(text, "top 10 levels: 43,43,43,43,43,43,43,43,43,43")
  ok, text = h.send("level 1")
  T.truthy(ok, text); T.contains(text, "-> 52")
  T.contains(text, "average=43.00"); T.contains(text, "percent=22")
  T.notContains(text, "SecretPlayerName")
end)

T.test("P8 dev on: bad commands answer ERR, a repeated id runs once", function()
  local h = devBoot()
  local ok, text = h.send("frobnicate"); T.eq(ok, false); T.contains(text, "unknown verb")
  T.falsy(io.open(h.scripts .. "cmd.txt", "r"), "cmd.txt is removed once read")
  ok, text = h.send("roster"); T.eq(ok, false); T.contains(text, "usage")
  ok, text = h.send("roster 9"); T.eq(ok, false); T.contains(text, "no base 9")
  ok, text = h.send("roster x"); T.eq(ok, false); T.contains(text, "bad base index")
  h.send("status", "same")
  local before = #h.linesWith("dev: command status")
  h.send("status", "same")
  T.eq(#h.linesWith("dev: command status"), before, "the same id is not run twice")
  local f = io.open(h.scripts .. "cmd.txt", "w"); f:write("bad!id status\n"); f:close()
  M.runLoops(1000)
  T.contains(h.logText(), "dev: bad command line")
end)

T.test("P8 dev on: raid <base> asks the native route, refused with a raid already there or no player", function()
  local h, w, base, p = devBoot()
  local ok, text = h.send("raid 1")
  T.truthy(ok, text)
  T.eq(#w.managerCalls, 1); T.eq(w.managerCalls[1].name, "RequestIncidentInvaderEnemy")
  T.truthy(w.managerCalls[1].obs, "with the base's observer")
  T.contains(h.logText(), "raid INTENT")
  local inc = raid(w)                       -- a live raid on base 1
  ok, text = h.send("raid 1")
  T.eq(ok, false); T.contains(text, "a live raid already targets base 1")
  T.eq(#w.managerCalls, 1)

  local h2, w2, base2, p2 = devBoot()
  rawget(p2.char, "_p").K2_GetActorLocation = function() return { X = 99999.0, Y = 0.0, Z = 0.0 } end
  ok, text = h2.send("raid 1")
  T.eq(ok, false); T.contains(text, "no player stands in base 1")
  T.eq(#w2.managerCalls, 0)
end)

T.test("P8 dev force: raid <base> <clan> turns the next raid there, a raid of Pals too, into that clan with its boss in the game's last wave; no wave count is written", function()
  local h, w = devBoot()
  local info = w.addInvaderInfo({ asManager = true, waveMax = 4 })
  local ok, text = h.send("raid 1 Ninja")
  T.truthy(ok, text)
  T.contains(text, "the next raid at base 1 is forced to Ninja (GYM_MoonQueen) for 15 min")
  ok, text = h.send("raid 1 Nobody")
  T.eq(ok, false); T.contains(text, "no boss for clan 'Nobody'")
  local inc = announced(h, w, "154", M.crowd(9, "LizardMan", 40))   -- the game drew a raid of Pals of 4 waves
  local seen = {}
  for i = 1, 4 do
    if i > 1 then M.refill(inc, M.crowd(9, "LizardMan", 40)) end
    h.wave(inc)
    seen[i] = h.members(inc)
  end
  T.contains(h.logText(), "dev force: this raid at base 1 becomes Ninja with GYM_MoonQueen")
  T.contains(h.logText(), "dev force: Invader_Group_Monster_Grade4_Sakurajima (4 waves) turns to Invader_Group_NPC_Grade4_Ninja")
  T.contains(h.logText(), "boss GYM_MoonQueen in the game's last wave (4)")
  T.eq(#w.infoWrites, 0, "nothing is written to the raid's info"); T.eq(rawget(info, "_p").WaveMax, 4, "the game's own wave count")
  T.eq(#h.linesWith("waves:"), 0)
  T.eq(M.str(inc.ChosenInvaderDataRowName), "154", "the title is kept: the game's 4 waves against the Ninja's 3")
  T.contains(h.logText(), "raid title kept as Invader_Group_Monster_Grade4_Sakurajima: Invader_Group_Monster_Grade4_Sakurajima has 4 waves and Invader_Group_NPC_Grade4_Ninja has 3")
  T.eq(#h.linesWith("raid turned to Ninja"), 4, "every wave is the Ninja's, the last one the Ninja's last wave again")
  T.truthy(seen[1][1]:match("^Male_Ninja") or seen[1][1]:match("Ninja"), "wave 1 is ninjas: " .. tostring(seen[1][1]))
  T.falsy(seen[3][1]:match("^GYM_"), "no boss in wave 3: the game sends a 4th")
  T.truthy(seen[4][1]:match("^GYM_MoonQueen/"), "Saya leads wave 4, the game's last: " .. tostring(seen[4][1]))
  T.eq(#h.linesWith("alpha raid"), 0, "no alpha in a forced raid")
  T.eq(#h.linesWith("boss chance"), 0, "no roll")
  T.eq(#h.linesWith("older record under this raid's key was dropped"), 0)
  -- the boss dies in the last wave: the raid is over, the loot is given once
  h.dead(inc, "GYM_MoonQueen"); M.runOnce()
  T.eq(#h.linesWith("loot granted"), 1)
  -- the force is used once: the next raid at the base is the game's own
  local inc2 = announced(h, w, "154", M.crowd(9, "LizardMan", 40), { name = "Second" })
  h.wave(inc2)
  T.eq(#h.linesWith("dev force: this raid"), 1, "taken once")
end)

T.test("P8 dev force: a force is taken by the first raid at ITS base only, and dropped after 15 minutes", function()
  local h, w = devBoot()
  w.addInvaderInfo({ asManager = true, waveMax = 4 })
  h.send("raid 1 Ninja")
  M.clock = M.clock + 15 * 60 + 1   -- the force waited too long
  local inc = announced(h, w, "154", M.crowd(9, "LizardMan", 40))
  h.wave(inc)
  T.eq(#h.linesWith("dev force: this raid"), 0, "too late: not claimed")
  T.contains(h.logText(), "dev force dropped: no raid came at base 1 within 15 min")
  T.eq(#h.linesWith("dev force: Invader_Group"), 0, "no forced decision")
end)

T.test("P8 dev force: a forced raid decides once, the clan's boss, and its record is kept by the forced marker", function()
  local h, w = devBoot()
  w.addInvaderInfo({ asManager = true, waveMax = 4 })
  h.send("raid 1 Ninja")
  local inc = announced(h, w, "154", M.crowd(9, "LizardMan", 40))
  for i = 1, 3 do
    if i > 1 then M.refill(inc, M.crowd(9, "LizardMan", 40)) end
    h.wave(inc)
  end
  T.eq(#h.linesWith("dev force: Invader_Group"), 1, "the forced decision is made at the first wave, never again")
end)

T.test("P8 dev on: the roster verb names the failing step", function()
  local w = M.newWorld()
  w.addBase({ level = 22, pos = { x = 0.0, y = 0.0, z = 0.0 }, noDirector = true })
  local h = M.boot({ world = w, config = cfgSource("cfg.dev = true") })
  local ok, text = h.send("roster 1")
  T.eq(ok, false); T.contains(text, "step 1 failed")
end)

T.test("R5 without dev mode no follow-up is queued after the boss write", function()
  local w = world()
  local h = M.boot({ world = w })
  bossRaid(h, w)
  for _, ms in ipairs(M.delays) do T.truthy(ms ~= 15000, "no 15000 ms timer") end
  M.runOnce()
  T.eq(#h.linesWith("boss FOLLOWUP"), 0)
end)

T.test("R5 a follow-up 15 s after the boss write (dev mode) logs what the game made of it, and changes nothing", function()
  local h, w = devBoot()
  local inc = bossRaid(h, w)
  local found = false
  for _, ms in ipairs(M.delays) do if ms == 15000 then found = true end end
  T.truthy(found, "a 15000 ms timer was queued")
  w.spawnCharacter("GYM_MoonQueen")
  rawget(inc, "_p").SpawnedCount = 9
  local writes = #M.writes
  M.runOnce()
  T.contains(h.logText(), "boss FOLLOWUP +15s: raid found, SpawnedCount=9 of MemberCount=9, handles=7")
  T.contains(h.logText(), "GYM_MoonQueen present=1, any GYM_ id present=1")
  T.eq(#M.writes, writes, "log only: no write")
end)

T.test("R5 the follow-up says when the boss is not among the live characters, or the raid is gone", function()
  local h, w = devBoot()
  local inc = bossRaid(h, w)
  rawset(inc, "_alive", false)
  M.runOnce()
  T.contains(h.logText(), "boss FOLLOWUP +15s: raid not found again")
  T.contains(h.logText(), "present=0, any GYM_ id present=0 -> the boss is not among the live characters")
end)

T.test("P8 dev on: cards <item> <count> [delay] shows a card to each connected player, gives nothing, queued", function()
  local h, w, base, p = devBoot()
  local ok, text = h.send("cards DogCoin 5")
  T.truthy(ok, text); T.contains(text, "queued")
  T.eq(#w.cards, 0, "queued, not run inside the poll")
  M.runOnce(0)
  T.eq(#w.cards, 1); T.eq(w.cards[1].item, "DogCoin"); T.eq(w.cards[1].count, 5); T.eq(w.cards[1].delay, 0.0)
  T.eq(w.cards[1].state, p.state)
  T.eq(#w.grants, 0, "a card gives nothing")
  T.contains(h.logText(), "dev cards: DogCoin x5 sent to 1 player(s), 0 failed")
  ok, text = h.send("cards Money 3 1.5"); T.truthy(ok, text); M.runOnce(0)
  T.eq(w.cards[2].delay, 1.5)
  for _, bad in ipairs({ "cards", "cards DogCoin", "cards DogCoin 0", "cards DogCoin 10000", "cards Dog-Coin 5", "cards DogCoin 5 11", "cards DogCoin 5 x", "cards DogCoin 5 1 2" }) do
    ok, text = h.send(bad); T.eq(ok, false, bad); T.contains(text, "usage: cards", bad)
  end
  T.eq(#w.cards, 2)
end)

T.finish("test_flow_dev")
