-- test_flow_gate: the beaten-boss gate, the real tower keys and who is really connected.
-- Needs REPRISAL_MOD and REPRISAL_TEST_TMP. Run under lua5.4 and lua. The shared setup is in flow_lib.lua.
local here = debug.getinfo(1, "S").source:gsub("^@", ""):match("^(.*)/[^/]*$") or "."
package.path = here .. "/?.lua;" .. package.path
local T = require("lib")
local M = require("mock")
local mod = assert(os.getenv("REPRISAL_MOD"), "REPRISAL_MOD not set")
local F = require("flow_lib")
local cfgSource, rowOf, world, ALL7, NINJA, raid = F.cfgSource, F.rowOf, F.world, F.ALL7, F.NINJA, F.raid
local bossWrites, play3, announced, ITEMS, lworld, bossRaid = F.bossWrites, F.play3, F.announced, F.ITEMS, F.lworld, F.bossRaid
local gateReads, gworld, ninjaRaid, allNinja, chanceLines, isBoss = F.gateReads, F.gworld, F.ninjaRaid, F.allNinja, F.chanceLines, F.isBoss

local FAILS = {
  { "the record object", { players = { { recordFail = "record" } } }, "step 1 failed: PalPlayerState.RecordData is not readable" },
  { "the flag struct", { players = { { recordFail = "flag" } } }, "step 2 failed: PalPlayerRecordData.TowerBossDefeatFlag is not readable" },
  { "the item array", { players = { { recordFail = "items" } } }, "step 3 failed: TowerBossDefeatFlag.Items is not readable" },
  { "the item keys", { players = { { itemFail = true } } }, "step 4 failed: no entry of TowerBossDefeatFlag.Items has a readable Key and Value" },
  { "keys the mod does not recognise", { players = { { towers = { ["1"] = true, ["2"] = true } } } }, "1 flag(s) keyed in a way the mod does not recognise" },
  { "the player's guild", { players = { { guild = false } } }, "step 2 failed: PalPlayerState.GuildBelongTo is not readable (1 player(s))" },
  { "the guild's id", { players = { { guildFail = "id" } } }, "step 3 failed: GuildBelongTo.ID is not readable (1 player(s))" },
  -- the last two: the raid still counts, on the shared counter, and that line says why the clan is not known (a second line)
  { "the base's clan", { base = { group = false } }, "step 1 failed: PalBaseCampModel.GroupIdBelongTo is not readable", 2 },
  { "the base's clan is the empty guid", { base = { group = "zero" } }, "the empty guid", 2 },
}

local function devGate(players, baseOpts, cfgExtra)
  local w, base, ps = gworld(players, baseOpts)
  local h = M.boot({ world = w, config = cfgSource("cfg.dev = true\n" .. (cfgExtra or "")) })
  return h, w, ps
end

-- the keys the real server gave for a player who had beaten five towers (2026-11-28)
local REAL_TOWERS = { BOSS_BATTLE_NAME_GrassBoss = true, BOSS_BATTLE_NAME_ForestBoss = true, BOSS_BATTLE_NAME_ElectricBoss = true,
  BOSS_BATTLE_NAME_DesertBoss = true, BOSS_BATTLE_NAME_SnowBoss = true }

local function staleOf(kind, extra)
  local o = { level = 99, pos = { x = 500.0, y = 500.0, z = 0.0 }, stale = kind }
  for k, v in pairs(extra or {}) do o[k] = v end
  return o
end

local function oldBody(level, pos)   -- a character whose state is destroyed and whose controller is gone
  local dead = M.newObject("PalPlayerState", {}); rawset(dead, "_alive", false)
  return M.newObject("PalPlayerCharacter", {
    CharacterParameterComponent = M.newObject("PalCharacterParameterComponent", { GetLevel = function() return level end }),
    CachedPlayerState = dead,
    K2_GetActorLocation = function() return { X = pos.x, Y = pos.y, Z = pos.z } end })
end

local function unreadKey(state, text)   -- an entry of the flag whose Key cannot be read
  local items = rawget(rawget(rawget(state, "_p").RecordData, "_p").TowerBossDefeatFlag.Items, "_items")
  for _, it in ipairs(items) do
    if rawget(it, "_p").Key:ToString():find(text, 1, true) then rawget(it, "_p").Key = nil end
  end
end

T.test("A1 gate yes: an online member of the clan has beaten the boss, the raid takes it", function()
  local w, base, ps = gworld()
  local h = M.boot({ world = w })
  local inc = ninjaRaid(h, w)
  T.contains(h.members(inc)[1], "GYM_MoonQueen")
  local items = rawget(rawget(ps[1].state, "_p").RecordData, "_p").TowerBossDefeatFlag.Items
  T.eq(rawget(items, "grew"), 0, "the record's item array is never read past its length")
  T.contains(h.logText(), "gate for GYM_MoonQueen: yes: online clan members=1 of 1 connected (beaten 1, not beaten 0, unreadable 0) clan read for 1, flags read for 1")
end)

T.test("A1 gate: the clan and the record are read from a queued task, never inside a hook frame", function()
  local w = gworld()
  local h = M.boot({ world = w })
  local inc = raid(w)
  M.refill(inc, M.crowd(5))
  local inFrame = gateReads(function() h.fire(M.WAVE_PATH, inc) end)
  T.eq(inFrame, 0, "the first-wave frame reads neither the clan nor the record")
  T.eq(#h.linesWith("gate for"), 0, "no answer yet")
  local queued = gateReads(function() M.runOnce(0) end)
  T.truthy(queued > 0, "the queued task reads them")
  T.eq(#h.linesWith("gate for GYM_MoonQueen: yes"), 1)
  M.refill(inc, M.crowd(7)); h.wave(inc)
  M.refill(inc, M.crowd(9))
  T.eq(gateReads(function() h.fire(M.WAVE_PATH, inc) end), 0, "the boss-wave frame reads neither")
  T.contains(h.members(inc)[1], "GYM_MoonQueen")
  -- the gate task is the same one-shot timer as the level's: integer delay 0
  for _, ms in ipairs(M.delays) do T.eq(math.type(ms), "integer") end
end)

T.test("A1 gate no: nobody online has beaten it, the raid stays a normal one, never another faction's boss", function()
  local w = gworld({ { towers = { GrassBoss = true, ForestBoss = true } } })   -- Zoe and Lily, not Saya
  local h = M.boot({ world = w, config = cfgSource(ALL7) })
  local inc = ninjaRaid(h, w)
  T.eq(#M.writes, 0, "not one write: no boss, no goon raised")
  T.truthy(allNinja(h, inc), "the same ninja crowd, no boss of any faction")
  T.eq(#h.members(inc), 9)
  T.contains(h.logText(), "gate for GYM_MoonQueen: no: online clan members=1 of 1 connected (beaten 0, not beaten 1, unreadable 0)")
  T.contains(h.logText(), "raid not eligible: no online member of the raided clan has beaten GYM_MoonQueen: no roll")
  T.eq(#h.linesWith("boss AFTER write"), 0)
  T.eq(#h.linesWith("goons:"), 0)
end)

T.test("A1 gate: only a member of the raided clan counts, wherever he stands; no member online is a no", function()
  -- another clan's player beat it and stands in the base: no
  local w = gworld({ { guild = 999 }, { guild = 700, towers = {} } })
  local h = M.boot({ world = w })
  local inc = ninjaRaid(h, w)
  T.truthy(allNinja(h, inc), "a stranger's record does not open the gate")
  T.contains(h.logText(), "gate for GYM_MoonQueen: no: online clan members=1 of 2 connected")
  -- a member far from the base, unknown position, beat it: yes
  local w2 = gworld({ { pos = { x = 900000.0, y = 0.0, z = 0.0 } }, { guild = 999 } })
  local h2 = M.boot({ world = w2 })
  local inc2 = ninjaRaid(h2, w2)
  T.contains(h2.members(inc2)[1], "GYM_MoonQueen")
  local w3 = gworld({ { pos = false, level = 43 } })
  local h3 = M.boot({ world = w3 })
  local inc3 = ninjaRaid(h3, w3)
  T.contains(h3.members(inc3)[1], "GYM_MoonQueen", "a member with no readable position counts: 'online' is not 'in the base'")
  -- nobody online
  local w4 = gworld({})
  local h4 = M.boot({ world = w4 })
  local inc4 = ninjaRaid(h4, w4)
  T.truthy(allNinja(h4, inc4))
  T.contains(h4.logText(), "gate for GYM_MoonQueen: no: online clan members=0 of 0 connected")
  -- only players of other clans online
  local w5 = gworld({ { guild = 999 } })
  local h5 = M.boot({ world = w5 })
  T.truthy(allNinja(h5, ninjaRaid(h5, w5)))
  T.contains(h5.logText(), "gate for GYM_MoonQueen: no: online clan members=0 of 1 connected")
end)

T.test("R2 gate: a connected member with no live character still counts as online", function()
  local w, base, ps = gworld({ { towers = { SakurajimaBoss = true } }, { towers = {} } })
  rawset(ps[1].char, "_alive", false)   -- his pawn is gone (dead, respawn screen); his PalPlayerState is still there
  local h = M.boot({ world = w })
  local inc = ninjaRaid(h, w)
  T.contains(h.members(inc)[1], "GYM_MoonQueen", "the member who beat Saya is connected: the boss comes")
  T.contains(h.logText(), "gate for GYM_MoonQueen: yes: online clan members=2 of 2 connected")
  -- and the same member alone, not beaten: a real no, with his count
  local w2, _, ps2 = gworld({ { towers = {} } })
  rawset(ps2[1].char, "_alive", false)
  local h2 = M.boot({ world = w2 })
  T.truthy(allNinja(h2, ninjaRaid(h2, w2)))
  T.contains(h2.logText(), "gate for GYM_MoonQueen: no: online clan members=1 of 1 connected")
end)

T.test("R2 gate: a state that says it is a logged-out player is not online", function()
  local w, base, ps = gworld({ { towers = { SakurajimaBoss = true } }, { towers = {} } })
  rawget(ps[1].state, "_p").bIsLogoutPlayer = true
  local h = M.boot({ world = w })
  local inc = ninjaRaid(h, w)
  T.truthy(allNinja(h, inc), "the only online member read has not beaten it")
  T.contains(h.logText(), "gate for GYM_MoonQueen: no: online clan members=1 of 1 connected")
end)

T.test("R2 gate: a flag with a key the mod does not know beside a known one is unreadable, never a silent no", function()
  local w = gworld({ { towers = { GrassBoss = true, DarkIslandBoss = true } } })
  local h = M.boot({ world = w })
  local inc = ninjaRaid(h, w)
  T.truthy(allNinja(h, inc), "gateUnreadable = no boss: the raid stays normal")
  T.contains(h.logText(), "gate for GYM_MoonQueen: unreadable:")
  T.contains(h.logText(), "1 flag(s) keyed in a way the mod does not recognise")
  local w2 = gworld({ { towers = { GrassBoss = true, DarkIslandBoss = true } } })
  local h2 = M.boot({ world = w2, config = cfgSource('cfg.gateUnreadable = "boss"') })
  T.contains(h2.members(ninjaRaid(h2, w2))[1], "GYM_MoonQueen", "gateUnreadable decides, as the brief says for an unreadable gate")
end)

T.test("A1 gate: one member who has beaten it is enough, the others may not have", function()
  local w = gworld({ { towers = {} }, { towers = { GrassBoss = true } }, { towers = { SakurajimaBoss = true } } })
  local h = M.boot({ world = w })
  local inc = ninjaRaid(h, w)
  T.contains(h.members(inc)[1], "GYM_MoonQueen")
  T.contains(h.logText(), "online clan members=3 of 3 connected (beaten 1, not beaten 2, unreadable 0)")
end)

T.test("A1 gate: each faction's boss is asked for its own tower", function()
  local hunter = "Invader_Group_NPC_Grade2_Hunter"    -- 2 waves
  local w = gworld({ { towers = { GrassBoss = true } } })
  local h = M.boot({ world = w, config = cfgSource(ALL7) })
  local a = w.newIncident({ row = rowOf(w, hunter), members = M.crowd(4, "Hunter_Bat", 10) })
  for _, n in ipairs({ 4, 6 }) do M.refill(a, M.crowd(n, "Hunter_Bat", 10)); h.wave(a) end
  T.contains(h.members(a)[1], "GYM_ElecPanda", "Zoe's tower is beaten: the Hunter raid gets her")
  local b = raid(w)
  play3(h, b)
  T.truthy(allNinja(h, b), "Saya's tower is not: the Ninja raid stays normal")
  -- the enum's own spelling, the boss id and a different case are all read
  for _, key in ipairs({ "EPalBossType::GrassBoss", "grassboss", "GYM_ElecPanda" }) do
    local w2 = gworld({ { towers = { [key] = true } } })
    local h2 = M.boot({ world = w2, config = cfgSource(ALL7) })
    local c = w2.newIncident({ row = rowOf(w2, hunter), members = M.crowd(4, "Hunter_Bat", 10) })
    for _, n in ipairs({ 4, 6 }) do M.refill(c, M.crowd(n, "Hunter_Bat", 10)); h2.wave(c) end
    T.contains(h2.members(c)[1], "GYM_ElecPanda", "key " .. key)
  end
  -- a tower name corrected in the config is read
  local w3 = gworld({ { towers = { MyOwnName = true } } })
  local h3 = M.boot({ world = w3, config = cfgSource("cfg.towerKeys.GYM_MoonQueen = { 'MyOwnName' }") })
  T.contains(h3.members(ninjaRaid(h3, w3))[1], "GYM_MoonQueen")
end)

for _, f in ipairs(FAILS) do
  T.test("A1 gate unreadable (" .. f[1] .. "): one line for the failing step, no boss by default, the boss with gateUnreadable = boss", function()
    local w = gworld(f[2].players, f[2].base)
    local h = M.boot({ world = w })
    local inc = ninjaRaid(h, w)
    T.truthy(allNinja(h, inc), "no boss")
    T.eq(#M.writes, 0)
    T.contains(h.logText(), "gate for GYM_MoonQueen: unreadable:")
    T.contains(h.logText(), f[3])
    T.eq(#h.linesWith(f[3]), f[4] or 1, "the failing step is said once (twice when the clan itself is what cannot be read)")
    T.contains(h.logText(), 'raid not eligible: gate unreadable and config.gateUnreadable is "no boss": no roll')
    local w2 = gworld(f[2].players, f[2].base)
    local h2 = M.boot({ world = w2, config = cfgSource("cfg.gateUnreadable = 'boss'") })
    local inc2 = ninjaRaid(h2, w2)
    T.contains(h2.members(inc2)[1], "GYM_MoonQueen")
    T.contains(h2.logText(), 'raid eligible: gate unreadable, config.gateUnreadable is "boss"')
  end)
end

T.test("A1 gate: a yes stands even when another player cannot be read; a member who cannot be read keeps a no from being a no", function()
  local w = gworld({ { guild = false }, {} })
  local h = M.boot({ world = w })
  T.contains(h.members(ninjaRaid(h, w))[1], "GYM_MoonQueen")
  local w2 = gworld({ { guild = false }, { towers = {} } })
  local h2 = M.boot({ world = w2 })
  T.truthy(allNinja(h2, ninjaRaid(h2, w2)))
  T.contains(h2.logText(), "gate for GYM_MoonQueen: unreadable:")
end)

T.test("A1 requireBeaten = false: no gate at all, no record and no player's clan is ever read, the boss comes", function()
  local w = gworld({ { towers = {} } })
  local h = M.boot({ world = w, config = cfgSource("cfg.requireBeaten = false") })
  local inc
  M.watch({ "RecordData", "GuildBelongTo", "TowerBossDefeatFlag" })
  inc = ninjaRaid(h, w)
  local n = #M.watchHits
  local hits = table.concat(M.watchHits, ",")
  M.unwatch()
  T.contains(h.members(inc)[1], "GYM_MoonQueen")
  T.eq(n, 0, "no read of the record or of a player's clan: " .. hits)
  T.eq(#h.linesWith("gate for"), 0); T.eq(#h.linesWith("gate:"), 0)
end)

T.test("A1 gate: a raid with no gate answer by its last wave gets no boss", function()
  local w = gworld()
  local h = M.boot({ world = w })
  local inc = raid(w)
  local real = M.runOnce
  M.runOnce = function() return 0 end                       -- no queued task ever runs between the waves
  M.refill(inc, M.crowd(5)); h.wave(inc)
  M.refill(inc, M.crowd(7)); h.wave(inc)
  M.refill(inc, M.crowd(9)); h.wave(inc)
  M.runOnce = real
  T.truthy(allNinja(h, inc))
  T.contains(h.logText(), "eligibility not known yet: the boss level is not prepared yet")
  T.contains(h.logText(), "no boss: the raid reached its last wave")
  T.eq(#M.writes, 0)
  -- also with gateUnreadable = boss: "no answer" is not "unreadable"
  local w2 = gworld()
  local h2 = M.boot({ world = w2, config = cfgSource("cfg.gateUnreadable = 'boss'") })
  local inc2 = raid(w2)
  M.runOnce = function() return 0 end
  M.refill(inc2, M.crowd(5)); h2.wave(inc2)
  M.refill(inc2, M.crowd(7)); h2.wave(inc2)
  M.refill(inc2, M.crowd(9)); h2.wave(inc2)
  M.runOnce = real
  T.truthy(allNinja(h2, inc2))
end)

T.test("A1 gate: a one-wave raid whose early hook did not fire has no answer by its only wave, so it gets no boss", function()
  local w = gworld()
  local h = M.boot({ world = w, config = cfgSource(ALL7) })
  local inc = w.newIncident({ row = rowOf(w, "Invader_Group_NPC_Grade1_Hunter"), members = M.crowd(6, "Hunter_Bat", 10) })
  h.wave(inc)
  T.eq(h.members(inc)[1], "Hunter_Bat/10/no")
  T.contains(h.logText(), "no boss: the raid reached its last wave")
  T.eq(#h.linesWith("gate for"), 0, "nothing is asked for a raid that cannot use the answer")
end)

T.test("A1 gate: decided once per raid, at its first wave", function()
  local w, base, ps = gworld({ { towers = {} } })
  local h = M.boot({ world = w })
  local inc = raid(w)
  M.refill(inc, M.crowd(5)); h.wave(inc)                    -- first wave: nobody has beaten it
  ps[1].setTowers({ SakurajimaBoss = true })
  M.refill(inc, M.crowd(7)); h.wave(inc)
  M.refill(inc, M.crowd(9)); h.wave(inc)
  T.truthy(allNinja(h, inc), "he beat it after the first wave: too late, the raid was decided")
  T.eq(#h.linesWith("gate for"), 1, "asked once")
  -- the other way round: beaten at the first wave, forgotten later
  local w2, b2, ps2 = gworld()
  local h2 = M.boot({ world = w2 })
  local inc2 = raid(w2)
  M.refill(inc2, M.crowd(5)); h2.wave(inc2)
  rawset(ps2[1].state, "_alive", false)                     -- he logs out
  M.refill(inc2, M.crowd(7)); h2.wave(inc2)
  M.refill(inc2, M.crowd(9)); h2.wave(inc2)
  T.contains(h2.members(inc2)[1], "GYM_MoonQueen")
  T.eq(#h2.linesWith("gate for"), 1)
end)

T.test("A1 gate: the shipped config gives a Hunter raid its boss (Zoe) once the gate says yes: it is no longer left alone", function()
  local w = gworld()
  local h = M.boot({ world = w })
  local inc = w.newIncident({ row = rowOf(w, "Invader_Group_NPC_Grade3_Hunter"), members = M.crowd(5, "Hunter_Bat", 10) })
  for _, c in ipairs({ 5, 7, 9 }) do M.refill(inc, M.crowd(c, "Hunter_Bat", 10)); h.wave(inc) end
  T.notContains(h.logText(), "no boss for faction Hunter")
  T.contains(h.members(inc)[1], "GYM_ElecPanda")
  T.eq(bossWrites(), 1)
end)

T.test("A1 gate: asked for a raid of a mapped faction whatever the chance (the gate comes before the roll); never for a monster raid or an unmapped faction", function()
  local w = gworld()
  local h = M.boot({ world = w, config = cfgSource("cfg.chanceStart = 0\ncfg.chanceStep = 0") })
  T.truthy(gateReads(function() ninjaRaid(h, w) end) > 0, "the gate is read first: the roll only comes for an eligible raid")
  T.eq(bossWrites(), 0, "chance 0: no boss")
  local w2 = gworld()
  local h2 = M.boot({ world = w2 })
  local n = gateReads(function()
    local m = w2.newIncident({ row = rowOf(w2, "Invader_Group_Monster_Grade3_Basic"), members = M.crowd(5, "SheepBall", 20) })
    for _, c in ipairs({ 5, 7, 9 }) do M.refill(m, M.crowd(c, "SheepBall", 20)); h2.wave(m) end
    local s = w2.newIncident({ row = rowOf(w2, "Invader_Group_NPC_Grade3_Sorajima"), members = M.crowd(5, "Sorajima_Bat", 10) })   -- Sorajima is not mapped by default
    for _, c in ipairs({ 5, 7, 9 }) do M.refill(s, M.crowd(c, "Sorajima_Bat", 10)); h2.wave(s) end
  end)
  T.eq(n, 0, "a monster raid and an unmapped faction never ask")
end)

T.test("A1 gate: no player name, id or clan id in any gate line", function()
  local w = gworld({ { name = "SecretPlayerName" }, { guild = 999 }, { guild = false } })
  local h = M.boot({ world = w })
  ninjaRaid(h, w)
  local all = h.logText()
  T.contains(all, "gate for GYM_MoonQueen")
  for _, secret in ipairs({ "SecretPlayerName", "SecretAccount", "9:9:9:9", "700:7:7:7", "999:7:7:7" }) do T.notContains(all, secret) end
end)

T.test("A1 dev verb beaten <base> also lists the field alphas an online clan member has defeated (NormalBossDefeatFlag keys)", function()
  local h = devGate({ { towers = { GrassBoss = true }, alphas = { BOSS_Anubis = true, BOSS_Kitsunebi = false, SomeSpawner_02 = true } }, { guild = 999, alphas = { BOSS_Other = true } } })
  local ok, text = h.send("beaten 1")
  T.truthy(ok, text)
  T.contains(text, "alpha flags read for 1, defeated (true) keys 2: BOSS_Anubis,SomeSpawner_02")
  T.notContains(text, "BOSS_Other"); T.notContains(text, "BOSS_Kitsunebi")
  local h2 = devGate({ { towers = { GrassBoss = true } } })
  local ok2, t2 = h2.send("beaten 1")
  T.truthy(ok2, t2); T.contains(t2, "alpha flags read for 0, defeated (true) keys 0: none")
end)

T.test("A1 dev verb beaten <base>: yes, no or unreadable for each mapped boss, the count of online members, the paths, the tower names", function()
  local h = devGate({ { name = "SecretPlayerName", towers = { GrassBoss = true, VikingBoss = true } }, { guild = 999 } }, nil, ALL7)
  local ok, text = h.send("beaten 1")
  T.truthy(ok, text)
  T.contains(text, "GYM_ElecPanda (Hunter) = yes"); T.contains(text, "GYM_SnowTigerBeastman (Viking) = yes")
  T.contains(text, "GYM_MoonQueen (Ninja) = no"); T.contains(text, "GYM_Horus (Police) = no")
  T.contains(text, "online clan members=1 of 2 connected")
  T.contains(text, "clan read for 2 by PalPlayerState.GuildBelongTo.ID against PalBaseCampModel.GroupIdBelongTo")
  T.contains(text, "flags read for 1 by PalPlayerState.RecordData.TowerBossDefeatFlag.Items[i].Key/Value")
  T.contains(text, "tower names seen in their flags: GrassBoss,VikingBoss")
  T.notContains(text, "SecretPlayerName"); T.notContains(text, "700:7:7:7")
  T.notContains(h.logText(), "SecretPlayerName")
  -- a failing step is named, the answer is unreadable
  local h2 = devGate({ { recordFail = "record" } })
  local ok2, t2 = h2.send("beaten 1")
  T.truthy(ok2, t2); T.contains(t2, "GYM_MoonQueen (Ninja) = unreadable"); T.contains(t2, "step 1 failed: PalPlayerState.RecordData is not readable")
  -- usage
  local h3, w3 = devGate()
  local ok3, t3 = h3.send("beaten"); T.eq(ok3, false); T.contains(t3, "usage: beaten <base>")
  ok3, t3 = h3.send("beaten 7"); T.eq(ok3, false); T.contains(t3, "no base 7")
  T.contains(select(2, h3.send("frobnicate")), "beaten")
  -- it writes nothing and runs no raid
  T.eq(#M.writes, 0); T.eq(#w3.managerCalls, 0)
end)

T.test("A1 gate: an answer prepared before the boss ids were known is asked again at the first wave, and the raid waits for it", function()
  -- the monster table is not readable at the first tick, so the raid is announced while no boss id is known: only the level is
  -- prepared. When the boss ids are checked and the first wave comes, the gate has no answer yet: the raid is not eligible yet.
  local w = M.newWorld({ items = ITEMS, noMonsterTable = true })
  w.addBase({ level = 22, pos = { x = 0.0, y = 0.0, z = 0.0 }, workers = { 43, 43, 43, 43, 43, 43, 43, 43, 43, 43 } })
  w.addPlayer({ level = 43, pos = { x = 1000.0, y = 1000.0, z = 0.0 }, towers = {} })
  local h = M.boot({ world = w })
  T.contains(h.logText(), "monster character table not readable yet")
  local inc = announced(h, w, NINJA, M.crowd(5))
  T.contains(h.logText(), "boss level prepared at its start")
  T.eq(#h.linesWith("gate for"), 0, "no boss id was known, no gate asked")
  local w2 = M.newWorld({ items = ITEMS })
  w.paths["/Game/Pal/DataTable/Character/DT_PalMonsterParameter.DT_PalMonsterParameter"] = w2.monsters
  w.paths["/Game/Pal/DataTable/Character/DT_PalMonsterParameter_Common.DT_PalMonsterParameter_Common"] = w2.paths["/Game/Pal/DataTable/Character/DT_PalMonsterParameter_Common.DT_PalMonsterParameter_Common"]
  M.runOnce()                                                 -- the start-up retry checks the boss ids
  T.contains(h.logText(), "bosses kept: Believer=GYM_LilyQueen FireCult=GYM_ThunderDragonMan Hunter=GYM_ElecPanda Labman=GYM_BlackGriffon Ninja=GYM_MoonQueen Police=GYM_Horus Viking=GYM_SnowTigerBeastman")
  h.wave(inc)
  T.contains(h.logText(), "eligibility not known yet: the gate has no answer yet")
  T.eq(#chanceLines(h), 0, "no roll without the gate's answer")
  T.eq(#h.linesWith("gate for GYM_MoonQueen: no"), 1, "the first wave's preparation asked it")
  M.refill(inc, M.crowd(7)); h.wave(inc)
  M.refill(inc, M.crowd(9)); h.wave(inc)
  T.falsy(isBoss(h, inc), "nobody online has beaten it")
  T.contains(h.logText(), "raid not eligible: no online member of the raided clan has beaten GYM_MoonQueen")
end)

T.test("F1 the gate reads the real prefixed keys: the five beaten towers open their bosses, Saya's (not beaten) is a real no", function()
  local w = gworld({ { towers = REAL_TOWERS } })
  local h = M.boot({ world = w, config = cfgSource(ALL7) })
  local a = w.newIncident({ row = rowOf(w, "Invader_Group_NPC_Grade2_Hunter"), members = M.crowd(4, "Hunter_Bat", 10) })
  for _, n in ipairs({ 4, 6 }) do M.refill(a, M.crowd(n, "Hunter_Bat", 10)); h.wave(a) end
  T.contains(h.members(a)[1], "GYM_ElecPanda", "Zoe: BOSS_BATTLE_NAME_GrassBoss is read")
  local b = raid(w)
  play3(h, b)
  T.truthy(allNinja(h, b), "the Ninja raid stays normal: Saya's tower is not among the five")
  T.contains(h.logText(), "gate for GYM_ElecPanda: yes: online clan members=1 of 1 connected (beaten 1, not beaten 0, unreadable 0)")
  T.contains(h.logText(), "gate for GYM_MoonQueen: no: online clan members=1 of 1 connected (beaten 0, not beaten 1, unreadable 0)")
  local v = w.newIncident({ row = rowOf(w, "Invader_Group_NPC_Grade2_Viking"), members = M.crowd(4, "Viking_Bat", 10) })
  for _, n in ipairs({ 4, 6 }) do M.refill(v, M.crowd(n, "Viking_Bat", 10)); h.wave(v) end
  T.contains(h.logText(), "gate for GYM_SnowTigerBeastman: no: online clan members=1 of 1 connected (beaten 0, not beaten 1, unreadable 0)", "Bjorn's guessed tower is not in the flag: a real no")
  T.notContains(h.members(v)[1], "GYM_", "the Viking raid stays normal")
  local others = {   -- boss id, tower, a group of its faction, its waves
    { "GYM_LilyQueen", "ForestBoss", "Invader_Group_NPC_Grade2_Believer", { 4, 6 } },
    { "GYM_ThunderDragonMan", "ElectricBoss", "Invader_Group_NPC_Grade2_FireCult", { 4, 6 } },
    { "GYM_Horus", "DesertBoss", "Invader_Group_NPC_Police", { 4, 6, 8 } },
    { "GYM_BlackGriffon", "SnowBoss", "Invader_Group_NPC_Grade2_Labman", { 4, 6 } },
  }
  for _, e in ipairs(others) do
    local w2 = gworld({ { towers = { ["BOSS_BATTLE_NAME_" .. e[2]] = true } } })
    local h2 = M.boot({ world = w2, config = cfgSource(ALL7) })
    local c = w2.newIncident({ row = rowOf(w2, e[3]), members = M.crowd(4, "Hunter_Bat", 10) })
    for _, n in ipairs(e[4]) do M.refill(c, M.crowd(n, "Hunter_Bat", 10)); h2.wave(c) end
    T.contains(h2.members(c)[1], e[1], e[2] .. " opens " .. e[1])
  end
end)

T.test("F1 the gate: a key the mod does not know, prefixed, still reads unreadable, never a silent no; a bare key reads like a prefixed one", function()
  local w = gworld({ { towers = { BOSS_BATTLE_NAME_GrassBoss = true, BOSS_BATTLE_NAME_DarkIslandBoss = true } } })
  local h = M.boot({ world = w })
  local inc = ninjaRaid(h, w)
  T.truthy(allNinja(h, inc), "gateUnreadable = no boss: the raid stays normal")
  T.contains(h.logText(), "gate for GYM_MoonQueen: unreadable:")
  T.contains(h.logText(), "1 flag(s) keyed in a way the mod does not recognise")
  -- and a key written without the prefix reads the same as with it
  local w2 = gworld({ { towers = { SakurajimaBoss = true } } })
  local h2 = M.boot({ world = w2 })
  T.contains(h2.members(ninjaRaid(h2, w2))[1], "GYM_MoonQueen", "bare key")
  local w3 = gworld({ { towers = { BOSS_BATTLE_NAME_SakurajimaBoss = true } } })
  local h3 = M.boot({ world = w3 })
  T.contains(h3.members(ninjaRaid(h3, w3))[1], "GYM_MoonQueen", "prefixed key")
end)

T.test("F2 the count of connected players: a stale character in the base is not counted, so the summary says 0 not receiving", function()
  for _, kind in ipairs({ "inactive", "orphan" }) do
    local w, base, p = lworld()
    local old = w.addPlayer(staleOf(kind))
    local h = M.boot({ world = w })
    local inc = bossRaid(h, w)
    h.dead(inc, "GYM_MoonQueen"); M.runOnce()
    T.contains(h.logText(), "1 receiving player(s), 0 failed, 0 connected player(s) not receiving", kind)
    T.eq(old.counts.Money, nil, kind .. ": the stale one receives nothing")
    T.truthy(p.counts.Money, "the live one does")
    T.contains(h.logText(), "stale player character(s) ignored (not really connected): 1 character whose state is stale (" .. (kind == "inactive" and "inactive state" or "no controller holds it") .. ")")
    T.notContains(h.logText(), "SecretPlayerName", "no name in the log")
  end
end)

T.test("F2 the reconnect: the old state and character of a player whose game crashed, beside his new ones, count as one player", function()
  local w, base, newOne = lworld()
  local oldChar = w.addPlayer(staleOf("inactive", { level = 62 }))   -- the old character of the same player, still in the world
  local h = M.boot({ world = w })
  local inc = bossRaid(h, w)
  h.dead(inc, "GYM_MoonQueen"); M.runOnce()
  T.contains(h.logText(), "loot granted: bracket 50 (boss level 52, members of the raided clan in the base (the boss's place could not be read)) | 1 receiving player(s), 0 failed, 0 connected player(s) not receiving")
  T.eq(#h.linesWith("loot receiver"), 1)
  T.eq(oldChar.counts.Money, nil, "the old character gets nothing")
  T.truthy(newOne.counts.Money, "the new one does")
end)

T.test("F2 the gate's online clan member: a stale state of a member who beat the boss is not online", function()
  for _, kind in ipairs({ "inactive", "orphan" }) do
    -- the one live member has not beaten Saya; the stale state has
    local w = gworld({ { towers = {} }, staleOf(kind, { towers = { SakurajimaBoss = true }, noChar = true }) })
    local h = M.boot({ world = w })
    local inc = ninjaRaid(h, w)
    T.truthy(allNinja(h, inc), kind .. ": the stale state's record does not open the gate")
    T.contains(h.logText(), "gate for GYM_MoonQueen: no: online clan members=1 of 1 connected")
    T.contains(h.logText(), "stale player state(s) ignored (not really connected): 1 " .. (kind == "inactive" and "inactive state" or "no controller holds it"))
    -- the same state, live: yes (the control)
    local w2 = gworld({ { towers = {} }, { towers = { SakurajimaBoss = true }, noChar = true } })
    local h2 = M.boot({ world = w2 })
    T.contains(h2.members(ninjaRaid(h2, w2))[1], "GYM_MoonQueen", "control: the same member, connected")
    T.contains(h2.logText(), "gate for GYM_MoonQueen: yes: online clan members=2 of 2 connected")
  end
end)

T.test("F2 the level's players in the base: a stale character is not one of them", function()
  local w, base, p = world()
  w.addPlayer(staleOf("inactive"))
  w.addPlayer(staleOf("orphan", { level = 80 }))
  local h = M.boot({ world = w })
  local inc = raid(w)
  play3(h, inc)
  T.contains(h.logText(), "players in base=1 (levels 43) palbox read=0 (party 0, box 0) workers read=10")
  T.notContains(h.logText(), "levels 43,99")
  T.notContains(h.logText(), "99,43")
  T.contains(h.members(inc)[1], "GYM_MoonQueen/52/no", "the level is the one of the live player alone")
end)

T.test("F2 the loot receivers: a stale character standing in the base gets nothing, even with lootTo = anyone in base", function()
  local w, base, p = lworld()
  local old = w.addPlayer(staleOf("inactive"))
  local h = M.boot({ world = w, config = cfgSource("cfg.lootTo = 'anyone in base'") })
  local inc = bossRaid(h, w)
  h.dead(inc, "GYM_MoonQueen"); M.runOnce()
  T.truthy(p.counts.Money); T.eq(old.counts.Money, nil)
  T.contains(h.logText(), "1 receiving player(s), 0 failed, 0 connected player(s) not receiving")
end)

T.test("F2 a character of a logged-out player, or held by a logout controller, is not connected", function()
  local w, base, p = lworld()
  local a = w.addPlayer({ level = 70, pos = { x = 300.0, y = 300.0, z = 0.0 } })
  rawget(a.char, "_p").bIsLogoutPlayer = true
  local b = w.addPlayer({ level = 71, pos = { x = 300.0, y = 300.0, z = 0.0 }, logoutController = true })
  local h = M.boot({ world = w })
  local inc = bossRaid(h, w)
  h.dead(inc, "GYM_MoonQueen"); M.runOnce()
  T.contains(h.logText(), "players in base=1 (levels 43)")
  T.contains(h.logText(), "1 receiving player(s), 0 failed, 0 connected player(s) not receiving")
  T.eq(a.counts.Money, nil); T.eq(b.counts.Money, nil)
  T.contains(h.logText(), "stale player character(s) ignored (not really connected): 1 character held by a logout controller, 1 logged-out character")
end)

T.test("F2 the fallback list of states leaves a stale state out too", function()
  local w, base, p = lworld()
  rawset(rawget(p.char, "_p"), "CachedPlayerState", nil)   -- no character gives a state: the states themselves are listed
  rawset(rawget(p.char, "_p"), "Controller", nil)          -- and none has a live controller to vouch for it and give it
  local old = w.addPlayer(staleOf("inactive", { noState = true }))
  local h = M.boot({ world = w })
  local inc = bossRaid(h, w)
  h.dead(inc, "GYM_MoonQueen"); M.runOnce()
  T.eq(old.counts.Money, nil, "the stale state is not a receiver")
  T.truthy(p.counts.Money, "the live one is, listed from the states")
  T.contains(h.logText(), "stale player state(s) ignored (not really connected): 1 inactive state")
  T.contains(h.logText(), "1 receiving player(s), 0 failed, 0 connected player(s) not receiving")
end)

T.test("F2 when the game's own player list cannot be read the flag still works, the rest counts as live and the log says so", function()
  -- no PalPlayerController at all
  local w = gworld({ { towers = {}, noController = true }, staleOf("inactive", { towers = { SakurajimaBoss = true }, noChar = true }), { towers = { SakurajimaBoss = true }, noChar = true, noController = true } })
  local h = M.boot({ world = w })
  local inc = ninjaRaid(h, w)
  T.contains(h.members(inc)[1], "GYM_MoonQueen", "the third player is connected as far as anyone can tell: counted")
  T.contains(h.logText(), "gate for GYM_MoonQueen: yes: online clan members=2 of 2 connected")
  T.contains(h.logText(), "stale player state(s) ignored (not really connected): 1 inactive state")
  T.contains(h.logText(), "could not be told live from stale (no PalPlayerController was found): counted as live")
  -- one controller whose PlayerState cannot be read: the list is not used, so an orphan state is counted (never dropped by a half-read list)
  local w2 = gworld({ { towers = {} }, { towers = {}, controllerFail = true } })
  local h2 = M.boot({ world = w2 })
  ninjaRaid(h2, w2)
  T.contains(h2.logText(), "gate for GYM_MoonQueen: no: online clan members=2 of 2 connected")
  T.contains(h2.logText(), "1 of 2 PalPlayerController(s) had no readable PlayerState")
end)

T.test("F2 the stale-state work never runs inside a hook frame (no FindAllOf of players in the wave frame or the death frame)", function()
  local w, base, p = lworld()
  w.addPlayer(staleOf("inactive"))
  local h = M.boot({ world = w })
  local seen = {}
  local real = _G.FindAllOf
  _G.FindAllOf = function(name) if M.inFrame then seen[#seen + 1] = name end; return real(name) end
  local inc = raid(w)
  for i, n in ipairs({ 5, 7, 9 }) do M.refill(inc, M.crowd(n)); h.wave(inc) end
  h.dead(inc, "GYM_MoonQueen"); M.runOnce()
  _G.FindAllOf = real
  T.eq(#seen, 0, "FindAllOf called inside a frame: " .. table.concat(seen, ","))
end)

T.test("F2 review: a live player whose character carries another (stale) state is still connected: his own live controller vouches for him", function()
  local w, base, ps = gworld({ {}, {} })
  local p = ps[1]
  local ghost = M.newObject("PalPlayerState", { InventoryData = M.newObject("PalPlayerInventoryData", {}) })   -- an inventory that takes nothing
  rawset(rawget(p.char, "_p"), "CachedPlayerState", ghost)   -- the character's own state is not the one his controller holds
  local h = M.boot({ world = w })
  local inc = bossRaid(h, w)
  h.dead(inc, "GYM_MoonQueen"); M.runOnce()
  T.truthy(p.counts.Money, "the live player with the odd state gets his loot")
  T.truthy(ps[2].counts.Money, "the other one too")
  T.contains(h.logText(), "players in base=2 (levels 43,43)")
  T.contains(h.logText(), "2 receiving player(s), 0 failed, 0 connected player(s) not receiving")
  T.notContains(h.logText(), "stale player character(s)", "nobody is dropped")
  -- the same character with NO live controller is judged by its state alone: the ghost is held by no controller, so stale (control)
  local w2, b2, ps2 = gworld({ {}, {} })
  local ghost2 = M.newObject("PalPlayerState", { InventoryData = rawget(ps2[1].state, "_p").InventoryData })
  rawset(rawget(ps2[1].char, "_p"), "CachedPlayerState", ghost2)
  rawset(rawget(ps2[1].char, "_p"), "Controller", nil)
  local h2 = M.boot({ world = w2 })
  local inc2 = bossRaid(h2, w2)
  h2.dead(inc2, "GYM_MoonQueen"); M.runOnce()
  T.eq(ps2[1].counts.Money, nil, "no controller vouches: the ghost state is stale")
  T.contains(h2.logText(), "stale player character(s) ignored (not really connected): 1 character whose state is stale (no controller holds it)")
end)

T.test("F2 review: two characters carrying one state are one player: one loot pass, one level, in either list order", function()
  for _, reversed in ipairs({ false, true }) do
    local w, base, p = lworld()
    local twin = M.newObject("PalPlayerCharacter", {
      CharacterParameterComponent = M.newObject("PalCharacterParameterComponent", { GetLevel = function() return 62 end }),
      CachedPlayerState = p.state,   -- the old body, re-linked to the new state; no controller of its own
      K2_GetActorLocation = function() return { X = 900.0, Y = 900.0, Z = 0.0 } end })
    w.add("PalPlayerCharacter", twin)
    if reversed then local l = w.byClass["PalPlayerCharacter"]; l[1], l[2] = l[2], l[1] end
    local h = M.boot({ world = w })
    local inc = bossRaid(h, w)
    h.dead(inc, "GYM_MoonQueen"); M.runOnce()
    local tag = reversed and "twin first" or "twin second"
    T.eq(#h.linesWith("loot receiver"), 1, tag .. ": one receiver line")
    local money = 0
    for _, g in ipairs(w.grants) do if g.item == "Money" then money = money + 1 end end
    T.eq(money, 1, tag .. ": one Money grant for one player")
    T.contains(h.logText(), "players in base=1 (levels 43)", tag .. ": his level counts once, the one the live controller holds")
    T.contains(h.logText(), "1 receiving player(s), 0 failed, 0 connected player(s) not receiving", tag)
    T.contains(h.logText(), "1 player character(s) shared a state with another character: counted once", tag)
  end
end)

T.test("F2 review: a character with no readable state and no live controller is an old body and counts for nothing; unjudgeable lists keep it live", function()
  local w, base, p = lworld()
  w.add("PalPlayerCharacter", oldBody(62, { x = 500.0, y = 500.0, z = 0.0 }))   -- in the base
  local h = M.boot({ world = w })
  local inc = bossRaid(h, w)
  h.dead(inc, "GYM_MoonQueen"); M.runOnce()
  T.contains(h.logText(), "players in base=1 (levels 43)", "the old body is not a player of the base")
  T.contains(h.logText(), "1 receiving player(s), 0 failed, 0 connected player(s) not receiving")
  T.contains(h.logText(), "stale player character(s) ignored (not really connected): 1 character with no readable state and no live controller")
  T.notContains(h.logText(), "could not be told live from stale")
  -- no PalPlayerController at all: the list cannot judge, the old body counts as live and the log says so (the old behaviour)
  local w2 = M.newWorld({ items = ITEMS })
  w2.addBase({ level = 22, pos = { x = 0.0, y = 0.0, z = 0.0 }, workers = { 43, 43, 43, 43, 43, 43, 43, 43, 43, 43 } })
  w2.addPlayer({ level = 43, pos = { x = 1000.0, y = 1000.0, z = 0.0 }, noController = true })
  w2.add("PalPlayerCharacter", oldBody(62, { x = 500.0, y = 500.0, z = 0.0 }))
  local h2 = M.boot({ world = w2 })
  local inc2 = bossRaid(h2, w2)
  h2.dead(inc2, "GYM_MoonQueen"); M.runOnce()
  T.contains(h2.logText(), "could not be told live from stale")
  T.notContains(h2.logText(), "character with no readable state")
end)

T.test("A1 review: an entry of the flag whose key cannot be read is never a silent no", function()
  -- Zoe's tower is beaten, Saya's entry cannot be read: it may be hers
  local w, base, ps = gworld({ { towers = { BOSS_BATTLE_NAME_GrassBoss = true, BOSS_BATTLE_NAME_SakurajimaBoss = true } } })
  unreadKey(ps[1].state, "Sakurajima")
  local h = M.boot({ world = w })
  local inc = ninjaRaid(h, w)
  T.truthy(allNinja(h, inc), "gateUnreadable = no boss: the raid stays normal")
  T.contains(h.logText(), "gate for GYM_MoonQueen: unreadable:")
  T.notContains(h.logText(), "gate for GYM_MoonQueen: no:")
  T.contains(h.logText(), "1 flag(s) with an entry whose key or value could not be read")
  -- an unreadable entry beside Saya's own true entry: yes, the wanted key was read
  local w2, b2, ps2 = gworld({ { towers = { BOSS_BATTLE_NAME_GrassBoss = true, BOSS_BATTLE_NAME_SakurajimaBoss = true } } })
  unreadKey(ps2[1].state, "Grass")
  local h2 = M.boot({ world = w2 })
  T.contains(h2.members(ninjaRaid(h2, w2))[1], "GYM_MoonQueen", "Saya's entry read true: yes")
  T.contains(h2.logText(), "gate for GYM_MoonQueen: yes:")
  -- no unreadable entry and Saya not beaten: a real no (control)
  local w3, b3, ps3 = gworld({ { towers = { BOSS_BATTLE_NAME_GrassBoss = true } } })
  local h3 = M.boot({ world = w3 })
  T.truthy(allNinja(h3, ninjaRaid(h3, w3)))
  T.contains(h3.logText(), "gate for GYM_MoonQueen: no:")
  T.notContains(h3.logText(), "could not be read")
end)

T.finish("test_flow_gate")
