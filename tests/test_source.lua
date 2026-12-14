-- Source checks: the rules of fact 7 and the dev gate, read from the code itself (comments removed).
-- Needs REPRISAL_MOD. Run under lua5.4 and lua.
local here = debug.getinfo(1, "S").source:gsub("^@", ""):match("^(.*)/[^/]*$") or "."
package.path = here .. "/?.lua;" .. package.path
local T = require("lib")
local mod = assert(os.getenv("REPRISAL_MOD"), "REPRISAL_MOD not set")

local FILES = { "Scripts/main.lua", "src/text.lua", "src/rules.lua", "src/game.lua", "src/state.lua", "src/world.lua", "src/boss.lua", "src/negotiator.lua", "src/fight.lua", "src/hooks.lua", "src/dev.lua" }

local function read(path)
  local f = assert(io.open(mod .. "/" .. path, "r"))
  local s = f:read("a")
  f:close()
  return s
end

-- STATUS.txt is gitignored: a fresh clone has none, and the checks that read it are skipped then.
local function readOptional(path)
  local f = io.open(mod .. "/" .. path, "r")
  if not f then return nil end
  local s = f:read("a")
  f:close()
  return s
end

local function strip(s)
  local out = {}
  for line in (s .. "\n"):gmatch("(.-)\n") do
    out[#out + 1] = (line:gsub("%-%-.*$", ""))
  end
  return table.concat(out, "\n")
end

local code = {}
for _, f in ipairs(FILES) do code[f] = strip(read(f)) end

local function each(fn) for _, f in ipairs(FILES) do fn(f, code[f]) end end
local function count(s, pat) local n = 0; for _ in s:gmatch(pat) do n = n + 1 end; return n end
-- s with its first plain-text part cut out (a block, to ask what the rest of the file does)
local function without(s, part)
  local a, b = s:find(part, 1, true)
  assert(a, "part not found: " .. part:sub(1, 40))
  return s:sub(1, a - 1) .. s:sub(b + 1)
end
-- every line of s that holds pat also holds each of the plain texts in need
local function everyLine(s, pat, ...)
  local need, bad = { ... }, {}
  for line in s:gmatch("[^\n]+") do
    if line:find(pat) then
      local ok = false
      for _, n in ipairs(need) do if line:find(n, 1, true) then ok = true end end
      if not ok then bad[#bad + 1] = line end
    end
  end
  return bad
end

T.test("F7 never call RequestIncidentInvaderEnemy_BP (not even named, comments included)", function()
  for _, f in ipairs(FILES) do T.notContains(read(f), "RequestIncidentInvaderEnemy_BP", f) end
end)

T.test("F7 one RegisterHook, in hooks.lua, on the four Blueprint paths, behind a StaticFindObject and a native-flag check", function()
  each(function(f, s)
    local n = count(s, "RegisterHook")
    if f == "src/hooks.lua" then T.truthy(n >= 1, "hooks.lua registers the hooks") else T.eq(n, 0, f .. " must not register hooks") end
  end)
  local h = code["src/hooks.lua"]
  T.contains(h, "BP_PalIncidentInvaderBase_C")
  T.contains(h, ':OnInitialized"')
  T.contains(h, ':DummyActorSetLoaction"')
  T.contains(h, ':OnDeadEnemy"')
  T.contains(h, ':OnEachDamage"')
  T.contains(h, "BP_AIADamageReaction_C")
  T.contains(h, "G.find(def.path)")
  T.contains(h, "(flags & FUNC_NATIVE) ~= 0")
  T.contains(h, "FUNC_NATIVE = 0x400")
  local a, b = h:find("G.find(def.path)", 1, true), h:find("pcall(RegisterHook", 1, true)
  T.truthy(a and b and a < b, "the lookup comes before the registration")
  T.eq(count(h, "path = [^\n]-:[%w_]+\""), 4, "four hook paths")
  each(function(f, s) T.falsy(s:find("\"/Script/Pal%.%w+:"), f .. " names a native function path") end)
end)

T.test("F7 no other way to catch a moment, no native hook, no hook from the load thread", function()
  each(function(f, s)
    for _, banned in ipairs({ "NotifyOnNewObject", "RegisterCustomEvent", "RegisterBeginPlay", "RegisterEndPlay", "RegisterLoadMap", "RegisterInitGameState", "UnregisterHook" }) do
      T.notContains(s, banned, f)
    end
  end)
  T.notContains(code["Scripts/main.lua"], "RegisterHook")
  T.notContains(code["Scripts/main.lua"], "hooks.start", "hooks.start is called by the timer, not by main")
  T.contains(code["src/hooks.lua"], "G.later(1000, function()")
end)

T.test("F7 no DataTable write, no row assignment, no write to a game object but the three member fields", function()
  -- the one write to the incident itself: its chosen row, the raid's title (G.setChosenRow, called by B.retitle alone)
  local TITLE = "inc.ChosenInvaderDataRowName = FName(rowName)"
  each(function(f, s)
    if f == "src/game.lua" then
      T.truthy(s:find(TITLE, 1, true), "the chosen row is written in G.setChosenRow")
      s = s:gsub(TITLE:gsub("%p", "%%%0"), "")
    end
    if f == "src/boss.lua" then
      -- the second write to the incident, B.grow's: the member count after the wave grew (the game's goal spacing and "all spawned" read it)
      T.eq(count(s, "inc%.MemberCount = now"), 1, "MemberCount is written once, in B.grow")
      s = s:gsub("inc%.MemberCount = now", "")
    end
    for _, banned in ipairs({ "AddRow", "RemoveRow", "EmptyTable", "SetRow", "GetRowStruct" }) do T.notContains(s, banned, f) end
    for _, obj in ipairs({ "inc", "state", "inv", "comp", "ch", "model", "mgr", "dt", "row", "param", "handle", "slot", "arr", "setting", "sp", "ip", "actor" }) do
      T.falsy(s:find("%f[%w_]" .. obj .. "%.[%w_]+%s*=[^=]"), f .. ": assignment to " .. obj .. ".<field>")
      T.falsy(s:find("%f[%w_]" .. obj .. "%[[^%]]+%]%s*=[^=]"), f .. ": assignment to " .. obj .. "[...]")
    end
  end)
  local g = code["src/game.lua"]
  for field in g:gmatch("%f[%w_]m%.([%w_]+) = ") do
    T.truthy(field == "CharacterID" or field == "Level" or field == "Otomo", "game.lua writes a member field other than CharacterID, Level, Otomo: " .. field)
  end
  -- B.grow's added members: the same three fields, nothing else
  for field in code["src/boss.lua"]:gmatch("%f[%w_]m%.([%w_]+) = ") do
    T.truthy(field == "CharacterID" or field == "Level" or field == "Otomo", "boss.lua writes a member field other than CharacterID, Level, Otomo: " .. field)
  end
  T.contains(code["src/boss.lua"], "m.CharacterID = FName(from.id)"); T.contains(code["src/boss.lua"], "m.Level = from.level"); T.contains(code["src/boss.lua"], "m.Otomo = FName(from.otomo or \"no\")")
  T.contains(g, "m.CharacterID = FName(id)"); T.contains(g, "m.Level = level"); T.contains(g, "m.Otomo = FName(\"no\")")
  T.contains(g, "m.Otomo = FName(otomo or \"no\")")
  for _, f in ipairs({ "src/hooks.lua", "src/dev.lua", "src/world.lua", "src/fight.lua", "src/negotiator.lua", "Scripts/main.lua" }) do T.eq(count(code[f], "G%.setMemberKind%("), 0, f .. " rewrites the members") end
  -- the one number the mod writes outside the member array: a negotiator's price, through one helper
  T.contains(g, "obj[field] = ", "the one generic number write, in G.writeNumber")
  T.truthy(count(code["src/negotiator.lua"], "G%.writeNumber%(") >= 1, "the price is written through G.writeNumber")
  T.eq(count(code["src/boss.lua"], "G%.writeNumber%("), 0)
  T.contains(code["src/negotiator.lua"], 'G.writeNumber(nz.comp, "InvaderCancelCost", new)')
  -- the waves are the game's own: the mod never writes a raid's wave count, reads no raid info and keeps no field for one
  for _, f in ipairs(FILES) do
    for _, word in ipairs({ "WaveMax", "waveChange", "waveTarget", "waveState", "PalInvaderInfo", "invaderInfo" }) do T.eq(count(code[f], word), 0, f .. " has " .. word) end
  end
  for _, f in ipairs({ "src/hooks.lua", "src/dev.lua", "src/world.lua" }) do T.eq(count(code[f], "G%.writeNumber%("), 0, f) end
  T.eq(count(code["src/hooks.lua"], "G%.finishIncident%("), 0, "the negotiator is sent away from queued tasks only (negotiator.lua)")
  T.truthy(count(code["src/boss.lua"], "G%.setChosenRow%(") >= 1, "the title is written through G.setChosenRow")
  for _, f in ipairs({ "src/hooks.lua", "src/dev.lua", "src/world.lua", "src/fight.lua", "Scripts/main.lua" }) do T.eq(count(code[f], "G%.setChosenRow%("), 0, f) end
end)

T.test("F7 timers: only the two game-thread ones, integer delays", function()
  each(function(f, s)
    for _, banned in ipairs({ "LoopAsync", "ExecuteWithDelay", "ExecuteAsync" }) do T.notContains(s, banned, f) end
    T.falsy(s:find("ExecuteInGameThread%f[^%w_]"), f .. " uses the timer with no delay")
    T.falsy(s:find("later%(%s*%d+%.%d"), f .. " passes a float delay")
    T.falsy(s:find("DelayedAction%(%s*%d+%.%d"), f)
  end)
  T.contains(code["src/game.lua"], "math.tointeger(ms) or 1000")
  T.contains(code["src/dev.lua"], "pcall(LoopInGameThreadWithDelay, 1000, poll)")
end)

T.test("F7 require nothing, load only from the mod's own folder", function()
  each(function(f, s)
    T.falsy(s:find("%f[%w_]require%f[^%w_]"), f .. " uses require")
    for _, banned in ipairs({ "loadfile", "loadstring", "package%.", "io%.popen", "os%.execute", "setfenv", "debug%.sethook" }) do T.falsy(s:find(banned), f .. " uses " .. banned) end
    for arg in s:gmatch("dofile%(([^)]*)%)") do T.truthy(arg:match("^%s*root"), f .. ": dofile(" .. arg .. ") is not under root") end
    for arg in s:gmatch("dofile,%s*([^)]*)%)") do T.truthy(arg:match("^root"), f .. ": dofile, " .. arg .. " is not under root") end
  end)
  T.truthy(code["Scripts/main.lua"]:find("pcall%(dofile, root %.%. "), "main loads with root")
  T.truthy(code["Scripts/main.lua"]:match('local root = source:match%("%^%(%.%*%[/\\\\%]%)Scripts%[/\\\\%]main%%%.lua%$"%)'), "root is the folder above Scripts")
end)

local function block(s, from, to)
  local a = s:find(from, 1, true)
  assert(a, "block start not found: " .. from)
  local b = s:find(to, a, true)
  assert(b, "block end not found: " .. to)
  return s:sub(a, b)
end

T.test("F7 a hook, a timer and a poll callback return nothing", function()
  T.falsy(block(code["src/hooks.lua"], "local args = table.pack(...)", "local function tryRegister"):find("%f[%w_]return%f[^%w_]"), "the hook wrapper returns")
  T.falsy(block(code["src/game.lua"], "local wrapped = function()", "pcall(ExecuteInGameThreadWithDelay"):find("%f[%w_]return%f[^%w_]"), "the timer wrapper returns")
  T.falsy(block(code["src/dev.lua"], "local function poll()", "function D.start"):find("%f[%w_]return%f[^%w_]"), "the poll returns")
  -- the chain callback and the begin callback end with bare returns only
  for _, blk in ipairs({ block(code["src/hooks.lua"], "local function chain()", "function H.begin") }) do
    for ret in blk:gmatch("return([^\n]*)") do T.eq(ret:match("^%s*$"), ret, "chain returns a value: " .. ret) end
  end
  -- ForEach / ForEachRow callbacks: no value is returned
  local g = code["src/game.lua"]
  T.falsy(g:match("ForEachRow%(function%(name, row%)([^\n]*)"):find("return"), "the ForEachRow callback returns")
  local obs = block(g, "mgr.Observers:ForEach(function(k, v)", "return byValue or byKey")
  for ret in obs:gmatch("return([^\n]*)") do
    T.truthy(ret:match("^%s*end%s*$") or ret:match("^ byValue or byKey$") or ret:match("^ [kv]:get%(%) end%)$"), "the ForEach callback returns a value: " .. ret)
  end
end)

T.test("F7 no game object kept at module level, none stored in the records", function()
  for _, f in ipairs({ "src/game.lua", "src/boss.lua", "src/negotiator.lua", "src/fight.lua", "src/hooks.lua", "src/dev.lua" }) do
    local s = code[f]
    T.falsy(s:find("\n  local [%w_]+ = G%.[%w_]+%("), f .. " keeps a game lookup at module level")
    T.falsy(s:find("\n  X%.[%w_]+ = G%.[%w_]+%("), f)
    T.falsy(s:find("\n  [%w_]+ = G%.[%w_]+%("), f)
  end
  -- what boss.lua and dev.lua put in the raid record: numbers, strings, booleans and plain copies
  local b = code["src/boss.lua"]
  local allowed = {
    bossWritten = "true", bossId = "rec.bossId or bossId", bossLevel = "level",
    bosses = "rec.bosses or {}", alphaNext = "(rec.alphaNext or 0) + per",   -- the bosses written: ids, the alpha picks (plain), booleans
    lastNote = "note", clanUsed = "clan", decided = { ['"hit"'] = true, ['"miss"'] = true }, raisedTo = "X.chance.advance(clan)",
    stepAt = "X.chance.step(clan)", counted = "true", synced = "true", preClaimed = "true", preRoll = "p",   -- preRoll: the plain pre-roll table of B.claimPreRoll
    group = "copyGid(group)", clan = "R.clanKey(rec.group)", clanWhy = { ["nil"] = true, gwhy = true },
    chosenBoss = { ["pick.id"] = true, ["f.bossId"] = true }, bossFaction = { ["pick.faction"] = true, ["f.faction"] = true }, alphaPick = "pick",
    forced = "f",   -- the dev force (D.claim, dev.lua): a plain table of a base id copy, strings and numbers
    alphaGate = "{ keys = gd.alphaKeySet, unreadable = gd.alphaUnreadable }",   -- plain values: spawner names set true, a boolean
    turnSkipped = "true", turnGrade = "picked", titleTried = "true", titleRow = "row",
    pre = "{ level = level, escort = math.max(d.escort, rec.pre and rec.pre.escort or 0), wave = wave, text = B.levelText(d), notes = d.notes, gid = copyGid(base.gid), pos = copyPos(base.pos) }",
    enhanced = { ["true"] = true, yes = true }, enhancedRolled = "true",   -- B.grow: the enhanced raid's own answer and that it was rolled
    grownWave = "rec.wave",   -- B.grow: the number of the wave it already looked at
    sizeExtra = "R.rollExtra(max, X.rng)", sizeM = "R.sizeMultiplier(rec.sizeExtra)",   -- B.enhance: the size rolled once, plain numbers
    waveRead = "rec.wave", waveBad = 'string.format("%d of %d", i, n)', waveMembers = "nil",   -- B.readWave: plain copies of the wave, a text, and the wave read
    bossWave = "first",   -- the first wave of the alpha plan (numbers only)
  }
  local seen = 0
  for field, value in (b .. "\n" .. code["src/negotiator.lua"] .. "\n" .. code["src/dev.lua"]):gmatch("\n%s+rec%.([%w_]+) = ([^\n]+)") do
    seen = seen + 1
    local want = allowed[field]
    local ok = want == value or (type(want) == "table" and want[value] == true)
    T.truthy(ok, "rec." .. field .. " = " .. value)
  end
  T.truthy(seen > 0, "the record fields boss.lua, negotiator.lua and dev.lua write (the dev force is dev.lua's)")
  T.contains(b, "rec.gates[id] = { answer = g.answer, online = g.counts.online }")
  T.contains(b, "local function copyGid(g) return g and { A = g.A, B = g.B, C = g.C, D = g.D } or nil end")
  T.contains(b, "local function copyPos(p) return p and { x = p.x, y = p.y, z = p.z } or nil end")
  T.contains(b, "local level = picks and pre.escort or pre.level")
end)

T.test("R4 R3 work that must stay out of a hook frame is queued: the loot grant, the raid preparation, the follow-up", function()
  local h, b = code["src/hooks.lua"], code["src/boss.lua"]
  T.eq(#everyLine(h, "B%.grantLoot%(", "G.later("), 0, "hooks.lua calls grantLoot only from a queued task")
  T.contains(h, "G.later(B.DEFER_MS, function() B.grantLoot(rec, G.actorPos(actor), entry) end)")
  T.eq(#everyLine(without(b, "function B.followUp"), "B%.followUp%(", "G.later("), 0, "the follow-up is called only from a queued task")
  T.contains(b, "if X.dev then G.later(B.FOLLOW_MS, function() B.followUp(key, bossId) end) end", "the follow-up probe is queued in dev mode only")
  T.contains(b, "B.DEFER_MS = 0")
  local prep = block(b, "function B.prepareRaid", "function B.computeLevel")
  T.contains(prep, "G.later(attempt == 1 and B.DEFER_MS or B.RETRY_MS, function()")
  T.contains(h, "B.prepareRaid(key, rec, ids)")
  T.contains(h, "local ids = { bossId }")
  T.contains(h, "if random then ids = B.bossIds() end", "random mode: the gate is asked for every boss at a later wave")
  -- round 3: nothing is worked out in the boss frame any more
  local place = block(b, "function B.place", "function B.followUp")
  T.eq(count(place, "G%.bases%("), 0); T.eq(count(place, "B%.computeLevel%("), 0)
  -- a raid is keyed by address and object name
  T.contains(code["src/game.lua"], 'return addr .. "|" .. name, true')
  T.contains(code["src/hooks.lua"], "local key = G.incidentKey(inc)")
  T.falsy(code["src/hooks.lua"]:find("G%.address%("), "hooks.lua keys nothing by the bare address")
end)

T.test("P8 the dev gate: dev.lua is loaded and started only when config.dev is true, no other file knows the command files", function()
  local m = code["Scripts/main.lua"]
  T.contains(m, 'local mDev = cfg.dev and load("dev") or nil')
  T.contains(m, "if cfg.dev then X.dev.start() end")
  T.eq(#everyLine(m, "X%.dev", "cfg.dev"), 0, "main touches X.dev only behind cfg.dev")
  for _, f in ipairs(FILES) do
    if f ~= "src/dev.lua" then
      T.notContains(read(f):gsub("%-%-[^\n]*", ""), "cmd.txt", f)
      T.notContains(code[f], "reply.txt", f)
      if f ~= "Scripts/main.lua" then T.notContains(code[f], "LoopInGameThreadWithDelay", f) end
    end
  end
  -- the dev features meet the normal path in a few seams, all of them `X.dev` (nil with dev off): boss.lua and hooks.lua read no cfg.dev
  for _, f in ipairs({ "src/boss.lua", "src/negotiator.lua", "src/hooks.lua" }) do
    T.notContains(code[f], "cfg.dev", f)
    T.notContains(code[f], "devForce", f)
    T.notContains(code[f], "forceDecide", f)
    T.notContains(code[f], "claimForce", f)
  end
  for _, f in ipairs({ "src/boss.lua", "src/negotiator.lua", "src/hooks.lua" }) do
    T.eq(#everyLine(code[f], "X%.dev%.", "X.dev then", "X.dev and"), 0, f .. " calls into dev.lua without testing X.dev on the same line")
  end
  T.contains(code["src/boss.lua"], "if wave == 0 and X.dev then X.dev.claim(rec, base) end")
  T.contains(code["src/hooks.lua"], "if X.dev then X.dev.decide(rec, group) end")
  T.contains(code["src/dev.lua"], 'X.scripts .. "cmd.txt"')
end)

T.test("P7 no player name, id or address is read for a log line", function()
  each(function(f, s)
    for _, banned in ipairs({ "PlayerNamePrivate", "PlayerUId", "AccountName", "NetAddress", "GetPlayerNetworkAddress", "DiscordPlayerUniqueID", "UniqueNetId", "GetPlayerName", "IPAddress" }) do
      T.notContains(s, banned, f)
    end
  end)
  each(function(f, s) T.falsy(s:find("log%([^\n]*[Aa]ddr"), f .. " logs an address") end)
end)

T.test("P7 the log file and the version line", function()
  local m = code["Scripts/main.lua"]
  T.contains(m, 'local logPath = root .. "reprisal.log"')
  T.contains(m, 'io.open(logPath, "a")')
  T.contains(m, '" loaded"')
  T.contains(m, '" WITH ERRORS: "')
  T.falsy(m:find('log("Reprisal v" .. rules.VERSION .. " loaded")', 1, true), "the loaded line is not written before the start is over")
  T.contains(m, '"[Reprisal] "')
  T.contains(code["src/rules.lua"], 'R.VERSION = "0.4.0-beta"')
end)

T.test("FB the fight-back: the arrival call is never made, the two calls are in one helper, the work is queued and the hook only names the controller", function()
  each(function(f, s) T.notContains(s, "OnInvaderArrived", f) end)
  T.contains(code["src/game.lua"], '"StopMovement"'); T.contains(code["src/game.lua"], '"StartCombatMode"')
  each(function(f, s) if f ~= "src/game.lua" then T.falsy(s:find("StopMovement") or s:find("StartCombatMode"), f .. " makes a combat call itself") end end)
  local f, h = code["src/fight.lua"], code["src/hooks.lua"]
  T.contains(f, "G.fight(", "the fight-back call is made from the queued task")
  T.contains(f, "G.later(B.DEFER_MS, function()")
  local frame = block(f, "function F.onHit(comp)", "local function raidOf")
  for _, banned in ipairs({ "G.marchAction", "G.incidents", "G.memberControllers", "G.fight", "G.readNum", "G.readStr", "G.rowGroup" }) do
    T.notContains(frame, banned, "the hook frame calls " .. banned)
  end
  T.contains(frame, "G.ownerOf(comp)")
  T.contains(h, "if cfg.fightBack then")
  T.contains(h, "X.fight.onHit(comp)")
  T.contains(f, 'G.readNum(inc, "InvaderType") == 1', "only a raid")
end)

T.test("shape: pure files hold no loader global, every src file is loaded", function()
  for _, f in ipairs({ "src/text.lua", "src/rules.lua" }) do
    for _, g in ipairs({ "FName", "StaticFindObject", "FindAllOf", "FindFirstOf", "RegisterHook", "ExecuteInGameThread", "LoopInGame", "print%(", "io%.", "os%.execute" }) do
      T.falsy(code[f]:find(g), f .. " uses " .. g)
    end
  end
  local m = code["Scripts/main.lua"]
  for _, name in ipairs({ "text", "rules", "game", "state", "world", "boss", "negotiator", "fight", "hooks", "menu", "dev" }) do T.contains(m, '"' .. name .. '"', name .. " is loaded") end
end)


T.test("A1 the gate and the clan lookup never run inside a hook frame: queued, answered in the record, read from plain values", function()
  local h, b = code["src/hooks.lua"], code["src/boss.lua"]
  for _, banned in ipairs({ "evaluateGate", "playerClan", "towerFlags", "baseGroup", "players%(", "G%.bases" }) do
    T.notContains(h, banned:gsub("%%", ""), "hooks.lua names " .. banned)
  end
  local prep = block(b, "function B.prepareRaid", "function B.computeLevel")
  T.contains(prep, "G.later(attempt == 1 and B.DEFER_MS or B.RETRY_MS, function()")
  local gc = block(b, "local function readGateAndClan", "function B.prepareRaid")
  T.contains(gc, "B.evaluateGate(", "the gate is evaluated in readGateAndClan")
  local a, c = prep:find("G.later(attempt == 1", 1, true), prep:find("readGateAndClan(rec, base, ids)", 1, true)
  T.truthy(a and c and a < c, "the gate and the clan are read inside the queued task")
  -- the wave frame itself: decide, eligibility, settle and place read only the record
  local place = block(b, "function B.place", "function B.followUp")
  for _, banned in ipairs({ "evaluateGate", "playerClan", "towerFlags", "baseGroup" }) do T.notContains(place, banned, "B.place names " .. banned) end
  local plain = block(b, "function B.eligibility", "function B.bossIds")
  T.falsy(plain:find("%f[%w_]G%."), "eligibility, decide and settle make no game call")
  -- the clan and the record are read in game.lua and called from boss.lua only (the gate task, the developer verb through it, the grant)
  for _, f in ipairs({ "src/hooks.lua", "src/dev.lua", "Scripts/main.lua", "src/rules.lua", "src/text.lua", "src/state.lua" }) do
    T.falsy(code[f]:find("G%.playerClan") or code[f]:find("G%.towerFlags"), f .. " reads the clan or the record")
  end
  T.contains(b, "G.towerFlags("); T.contains(b, "G.playerClan(", "the gate and the loot receivers")
  T.contains(code["src/dev.lua"], "B.evaluateGate(base, ids)")
end)

T.test("A1 the gate: a raid with no answer is never eligible, and the switch and the fallback are the config's", function()
  local b = code["src/boss.lua"]
  T.contains(b, 'if not cfg.requireBeaten then return "yes" end')
  T.contains(b, 'if cfg.gateUnreadable == "boss" then return "yes"')
  T.contains(b, 'if not g then return "pending"')
  T.contains(b, 'if not rec.pre then return "pending"')
  T.contains(b, "if cfg.requireBeaten and not rec.decided then")
end)

T.test("R3 the minimum level is a hard gate: tested at eligibility and again before the write, on the level after the clamp", function()
  local b = code["src/boss.lua"]
  local el = block(b, "function B.eligibility", "function B.decide")
  T.contains(el, "cfg.minBossLevel[bossId] or 0")
  T.contains(el, "rec.pre.level < min")
  local place = block(b, "function B.place", "function B.followUp")
  T.contains(place, "cfg.minBossLevel[bossId] or 0")
  T.contains(place, "pre.level < min")
  local a, c = place:find("pre.level < min", 1, true), place:find("G.rewriteMember(", 1, true)
  T.truthy(a and c and a < c, "the minimum is checked before the write")
  -- the level of the record is the clamped one: R.bossLevel clamps, B.computeLevel passes its result
  T.contains(code["src/rules.lua"], "if level < inp.minLevel then")
  T.contains(code["src/rules.lua"], "level > inp.maxLevel then level, clamped")
end)

T.test("R4 the chance: one roll in decide, only for an eligible raid, the counters move through state.lua only", function()
  local b, h = code["src/boss.lua"], code["src/hooks.lua"]
  -- the draws that pick (a boss, an alpha) are in chooseAlpha and chooseBoss; the chance roll is R.roll, called with X.rng by decide and by the negotiator's pre-roll; no draw for a raid's wave count
  T.falsy(without(b, block(b, "function B.chooseAlpha", "function B.count")):find("X%.rng%("), "boss.lua draws only in chooseAlpha and chooseBoss, and through R.roll")
  T.contains(block(b, "function B.chooseBoss", "function B.count"), "X.rng()")
  T.contains(block(b, "function B.chooseAlpha", "function B.chooseBoss"), "R.pickAlphas(eligible, n, X.rng)")
  T.contains(block(b, "function B.chooseAlpha", "function B.chooseBoss"), "R.alphaCountFor(m, g, X.rng)")
  T.contains(block(b, "function B.chooseAlpha", "function B.chooseBoss"), "R.alphaPlan(n, last, from, X.rng)")
  T.eq(count(block(b, "function B.chooseAlpha", "function B.chooseBoss"), "R%.alphaCountFor"), 1, "the alphas' count is drawn once, in chooseAlpha")
  T.eq(count(b, "R%.alphaCountFor"), 1, "and nowhere else in boss.lua")
  T.eq(count(b, "B%.chooseAlpha%("), 2, "chooseAlpha (its definition and) one caller, B.decide: the wave hook, the queued task and the negotiator's rule A all go through it")
  T.eq(count(h, "X%.rng"), 0, "hooks.lua rolls nothing itself")
  local dec = block(b, "function B.decide", "function B.settle")
  T.contains(dec, "R.roll(chance, X.rng)")
  local pr = block(code["src/negotiator.lua"], "function N.preRoll", "function N.raisePrice")
  T.falsy(pr:find("X.chance.advance", 1, true) or pr:find("B.count(", 1, true), "the pre-roll made at the negotiator counts nothing: the raid counts itself")
  T.falsy(b:find("B.raidKnown", 1, true) or b:find("B.raidHit", 1, true) or b:find("pals off", 1, true), "the old kind-and-price path is gone")
  local a, c = dec:find('if state ~= "yes" then', 1, true), dec:find("R.roll(chance, X.rng)", 1, true)
  T.truthy(a and c and a < c, "the eligibility test comes before the roll")
  T.contains(dec, "if rec.decided then return rec.decided end")
  local cnt = block(b, "function B.count", "function B.decide")
  T.falsy(without(b, cnt):find("X%.chance%.advance%("), "one place raises a counter: B.count, once per raid")
  T.contains(cnt, "X.chance.advance(clan)")
  T.contains(cnt, "if rec.counted then return rec.stepAt end")
  T.eq(count(h, "X%.chance"), 0, "hooks.lua moves no counter itself: it calls B.count")
  T.contains(b, "X.chance.reset(", "a boss that was placed")
  T.falsy(b:find("bossChance"), "the old fixed chance is gone")
  T.falsy(read("config.lua"):gsub("%-%-[^\n]*", ""):find("bossChance"), "config.lua no longer has it")
  -- a counter changes only through state.lua, in plain numbers, and is written from a queued task
  local st = code["src/state.lua"]
  T.eq(#everyLine(without(st, "function S.write()"), "S%.write%(", "G.later("), 0, "the file is written only from a queued task")
  T.contains(st, "G.later(0, function() queued = false; S.write() end)")
  for _, f in ipairs({ "src/boss.lua", "src/negotiator.lua", "src/hooks.lua", "src/game.lua", "src/rules.lua", "src/text.lua" }) do
    T.falsy(code[f]:find("%f[%w_]io%.") or code[f]:find("os%.rename") or code[f]:find("os%.remove"), f .. " touches a file")
  end
  -- write beside, then rename; remove only when the rename onto an existing file failed
  local w = block(st, "function S.write()", "local function flushSoon")
  local o, r1 = w:find('io.open(tmp, "wb")', 1, true), w:find("os.rename(tmp, path)", 1, true)
  T.truthy(o and r1 and o < r1, "the new file is written before the rename")
  local rm = w:find("pcall(os.remove, path)", 1, true)
  T.truthy(rm and r1 < rm, "the old file is removed only after the first rename failed")
  T.truthy(w:find("os.rename", rm, true), "the second rename follows the remove")
  T.contains(st, 'X.root .. "reprisal-state.txt"')
  T.contains(code["Scripts/main.lua"], "X.chance.load()", "read at start")
  -- the log says the step and the chance, never a clan key
  T.falsy(st:find("log%([^\n]*clan%)") or st:find("log%([^\n]*key"), "state.lua logs no clan key")
  T.falsy(b:find("X%.log%([^\n]*rec%.clan[,%)]"), "boss.lua logs no clan key")
end)

T.test("R5 the early hook reads InvaderType and the key in its frame, queues the rest, and the fallback stays", function()
  local h = code["src/hooks.lua"]
  local init = block(h, "local function onInit(args)", "local function classify(inc)")
  T.contains(init, 'G.readNum(inc, "InvaderType") ~= 1')
  T.contains(init, "G.incidentKey(inc)")
  T.contains(init, "B.prepareRaid(key, rec, ids)")
  for _, banned in ipairs({ "G%.bases", "G%.players", "G%.connected", "G%.roster", "G%.targetBase", "G%.live", "FindAllOf", "G%.find%(", "ChosenInvaderDataRowName", "readStr", "G%.handleCount", "memberCount" }) do
    T.falsy(init:find(banned), "the init frame uses " .. banned)
  end
  T.contains(h, '{ name = "init", path = BASE .. ":OnInitialized", fn = onInit }')
  local wave = block(h, "local function onWave(args)", "local function onDead(args)")
  T.contains(wave, "local ids = { bossId }")
  T.contains(wave, "B.prepareRaid(key, rec, ids)")
  T.contains(wave, "B.decide(rec, bossId)")
  local frame = block(h, "local function classify(inc)", "local function onDead(args)")   -- the classification and the wave itself
  T.falsy(frame:find("G%.bases") or frame:find("computeLevel") or frame:find("evaluateGate"), "the wave frame works nothing out that needs the game")
  T.contains(wave, "local c = classify(inc)")
  T.falsy(wave:find("G%.readNum") or wave:find("G%.readStr"), "onWave itself reads nothing: classify holds the in-frame reads")
end)

T.test("R1 the name: no file but the history notes of STATUS.txt says the old name, and the new one is where it belongs", function()
  local old = "Pali" .. "sade"
  local list = { "config.lua", "loot.lua", "README.md", "enabled.txt", "Scripts/main.lua", "src/text.lua", "src/rules.lua", "src/game.lua", "src/state.lua",
    "src/boss.lua", "src/negotiator.lua", "src/hooks.lua", "src/dev.lua", "tests/lib.lua", "tests/mock.lua", "tests/flow_lib.lua", "tests/test_flow_alpha.lua", "tests/test_flow_announce.lua", "tests/test_flow_chance.lua", "tests/test_flow_dev.lua", "tests/test_flow_gate.lua", "tests/test_flow_level.lua", "tests/test_flow_log.lua", "tests/test_flow_loot.lua", "tests/test_flow_negotiator.lua", "tests/test_flow_page.lua", "tests/test_flow_raid.lua", "tests/test_flow_random.lua", "tests/test_flow_waves.lua", "tests/test_flow_world.lua", "tests/test_rules.lua",
    "tests/test_source.lua", "tests/run.sh", "tests/mutations.py", "tests/gen_fixture.py" }
  for _, f in ipairs(list) do T.falsy(read(f):lower():find(old:lower(), 1, true), f .. " still says the old name") end
  local st = readOptional("STATUS.txt")
  if st then
    local first = st:match("^[^\n]*")
    T.contains(first, "REPRISAL"); T.falsy(first:lower():find(old:lower(), 1, true), "the title of STATUS.txt")
    -- the old name stays in STATUS.txt only inside the history note
    for line in st:gmatch("[^\n]+") do
      if line:lower():find(old:lower(), 1, true) then T.truthy(line:find("HISTORY", 1, true) or line:find("old name", 1, true) or line:find("working name", 1, true), "STATUS.txt line: " .. line:sub(1, 80)) end
    end
  end
  T.contains(read("README.md"):match("^[^\n]*"), "Reprisal - Boss Raids")
  local m = code["Scripts/main.lua"]
  T.contains(m, 'local logPath = root .. "reprisal.log"')
  T.contains(m, '"[Reprisal] "')
  T.contains(m, '"Reprisal" ..')
  T.contains(read("tests/run.sh"), "REPRISAL_MOD")
  T.contains(read("README.md"), "`Mods/Reprisal/`")
end)

T.test("A2 loot lines come only from loot.lua: no item id in the code, the flat config list is gone", function()
  for _, f in ipairs(FILES) do
    for _, id in ipairs({ "Money", "DogCoin", "PalSphere", "PalUpgradeStone", "ExpBoost", "LvUP", "Rankup" }) do
      local plain = code[f]:gsub("R%.CARD_PREFIX", ""):gsub("R%.BOOK_PREFIX", "")
      T.falsy(plain:find('"' .. id), f .. " names the item " .. id)
    end
  end
  T.contains(code["src/rules.lua"], 'R.CARD_PREFIX, R.BOOK_PREFIX = "SkillCard_", "WorkSuitability_AddTicket_"')
  T.falsy(code["src/rules.lua"]:find("cfg%.loot%f[^%w_]") or code["src/boss.lua"]:find("cfg%.loot%f[^%w_]"), "the flat config.loot list is not read")
  T.notContains(read("config.lua"):gsub("%-%-[^\n]*", ""), "loot =")
  T.contains(code["Scripts/main.lua"], 'pcall(dofile, root .. "loot.lua")')
  T.contains(code["src/hooks.lua"], "R.checkLootTable(X.lootRaw, G.itemExists)")
  -- every roll is per receiving player, inside the loop over the receivers
  local loop = block(code["src/boss.lua"], "for i, e in ipairs(receivers) do", "X.stats.loots")
  T.contains(loop, "R.rollBracket(plan, bossId, bracket, X.rng)")
  T.falsy(without(code["src/boss.lua"], loop):find("R%.rollBracket%("), "no loot roll outside the loop over the receivers")
end)

T.test("A2 loot.lua is plain data: no function, no file, no loader global", function()
  local s = strip(read("loot.lua"))
  for _, banned in ipairs({ "function", "require", "dofile", "io%.", "os%.", "FName", "FindAllOf", "StaticFindObject", "print" }) do
    T.falsy(s:find("%f[%w_]" .. banned), "loot.lua uses " .. banned)
  end
  T.truthy(s:find("^%s*local brackets = {"), "starts with the table")
end)

T.test("R2 the shipped ceiling is 100, above the game's cap of 80, and config.lua, the README and STATUS.txt say so", function()
  local c, readme, status = read("config.lua"), read("README.md"), readOptional("STATUS.txt")
  T.truthy(strip(c):find("\n  maxLevel = 100,", 1, true))
  local R = dofile(mod .. "/src/rules.lua")
  local cfg = R.checkConfig({ maxLevel = 100 })
  T.eq((R.ceiling(cfg, 80)), 100, "maxLevel = 100 is honoured over a cap of 80")
  T.eq((R.ceiling(R.checkConfig({ maxLevel = 0 }), 80)), 80, "0 is the game's cap")
  local flat = c:gsub("%s*\n%s*%-%-%s*", " ")
  T.contains(flat, "honoured as it is, ABOVE the game's own level cap too")
  T.contains(flat, "0 = the game's own cap")
  T.falsy(flat:find("cannot be reached, whatever maxLevel says", 1, true), "config.lua still says the old thing")
  T.falsy(flat:find("never above the game's cap", 1, true), "config.lua still says the ceiling is never above the cap")
  T.contains(flat, "Seen: a boss up to level 57 as a raider")
  local rflat = readme:gsub("%s+", " ")
  T.falsy(rflat:find("whatever `maxLevel` says", 1, true), "the README still says brackets 90 and 100 cannot be reached")
  T.contains(rflat, "`maxLevel` (100 by default, above the game's own cap of 80)")
  if status then T.contains((status:gsub("%s+", " ")), "a boss above the game's cap of 80 (maxLevel is 100") end
end)

-- ================================================================ round 4

T.test("F1 the tower keys: the prefix is the game's own, dropped in one place, and the config names the five known towers with it", function()
  T.contains(code["src/rules.lua"], 'R.TOWER_PREFIX = "BOSS_BATTLE_NAME_"')
  T.contains(code["src/rules.lua"], "if k:sub(1, #pre) == pre then k = k:sub(#pre + 1) end")
  local c = read("config.lua")
  local n = 0
  for _ in c:gmatch('{ "BOSS_BATTLE_NAME_%w+" }') do n = n + 1 end
  T.truthy(n >= 5, "the known towers are named with the prefix in config.lua")
  T.contains(c, "-- Saya: game text, not seen in a flag yet"); T.contains(c, "-- Bjorn: game text, not seen in a flag yet")
  T.falsy(strip(c):find("DarkIslandBoss"), "DarkIslandBoss stays unknown (a key the mod does not know reads unreadable)")
end)

T.test("F2 who is really connected: judged in game.lua only, from the game's own controller list and the inactive flag, one pass per list", function()
  local g = code["src/game.lua"]
  T.contains(g, 'G.live("PalPlayerController")')
  T.contains(g, 'G.read(st, "bIsInactive")')
  T.contains(g, 'G.className(ctl):find("LogoutPlayerController", 1, true)')
  for _, f in ipairs({ "src/boss.lua", "src/negotiator.lua", "src/hooks.lua", "src/dev.lua", "src/state.lua", "src/rules.lua" }) do
    T.falsy(code[f]:find("liveContext") or code[f]:find("stateStatus") or code[f]:find("PalPlayerController") or code[f]:find("bIsInactive"), f .. " judges who is connected")
  end
  -- the gate, the level and the loot all take their players from the two judged lists, never from FindAllOf directly
  for _, f in ipairs({ "src/boss.lua", "src/negotiator.lua", "src/hooks.lua", "src/dev.lua" }) do
    T.falsy(code[f]:find('FindAllOf%(%s*"PalPlayer'), f .. " lists players by itself")
    T.falsy(code[f]:find('G%.live%("PalPlayer'), f .. " lists players by itself")
  end
  T.contains(code["src/game.lua"], 'G.live("PalPlayerState")', "the judged lists"); T.contains(code["src/game.lua"], 'G.live("PalPlayerCharacter")')
  -- no name, id or address in the line that says what was ignored
  T.falsy(code["src/game.lua"]:find("noteLive%([^\n]*Name"), "the note carries counts and reasons only")
end)

T.test("round 4 review: the controller vouches for its character, one entry per state, the flag's unreadable count reaches the gate", function()
  local g, b, r = code["src/game.lua"], code["src/boss.lua"], code["src/rules.lua"]
  T.contains(g, "ctx.byController[ca] = st or false")
  T.contains(g, "local held = ca and ctx.byController[ca]")
  T.contains(g, "character with no readable state and no live controller")
  T.contains(g, "at[a] = #kept")
  T.contains(b, "p.unreadable = type(fwhy) == \"table\" and fwhy.unreadable or 0")
  T.contains(b, "R.beatenFrom(p.flags, want, all_, p.unreadable)")
  T.contains(r, "function R.beatenFrom(flags, want, all, unreadable)")
  T.falsy(g:find("AGameMode"), "no claim that the engine moves a dropped state into an inactive list")
  T.falsy(g:find("moves a dropped player"), "same")
end)

T.test("F3 the announcement: on by default, no call and no lookup when off, one queued call when on, never in a hook frame", function()
  local c = strip(read("config.lua"))
  T.contains(c, "\n  announce = true,")
  T.contains(code["src/rules.lua"], 'lootTo = "clan in base", announce = true,')
  T.contains(code["src/rules.lua"], "cfg.announce = raw.announce ~= false")
  local g, b, h, d = code["src/game.lua"], code["src/boss.lua"], code["src/hooks.lua"], code["src/dev.lua"]
  for _, f in ipairs({ "src/boss.lua", "src/negotiator.lua", "src/hooks.lua", "src/dev.lua", "src/rules.lua", "Scripts/main.lua", "src/state.lua" }) do T.notContains(code[f], "SendSystemAnnounce", f) end
  T.falsy(h:find("G%.announce") or d:find("G%.announce"), "neither a hook nor the dev poll calls it")
  -- the automatic one: the switch is the first thing queueAnnounce looks at, and the send is queued on the delay-0 timer
  local q = block(b, "function B.queueAnnounce", "function B.sendAnnounce")
  local a1, a2, a3 = q:find("if not cfg.announce then return false end", 1, true), q:find("R.announceText(", 1, true), q:find("G.later(B.DEFER_MS", 1, true)
  T.truthy(a1 and a2 and a3 and a1 < a2 and a2 < a3, "switch, text, queued send, in that order")
  T.falsy(q:gsub("G%.later%(", ""):find("G%.[%w_]+%("), "queueAnnounce makes no game call but the timer")
  local place = block(b, "function B.place", "function B.queueAnnounce")
  local w, qa = place:find("G.rewriteMember(", 1, true), place:find("B.queueAnnounce(", 1, true)
  T.contains(place, "B.queueAnnounce(bossId, rec.bossFaction or rec.faction, alpha)")
  T.truthy(w and qa and w < qa, "no announcement is queued before the boss was written")
  T.contains(d, "G.later(B.DEFER_MS, function() B.sendAnnounce(text, true) end)")
  -- the dev verb is behind the dev gate like every verb; the loader function comes from the one function object only
  T.contains(g, 'G.call(util, "SendSystemAnnounce", ctxObj, text)')
  T.contains(g, "G.find(G.PATHS.utility)")
end)

T.test("W0 the World Settings page: menu.lua alone watches for the screen and hooks it, behind a lookup and a native-flag check", function()
  local m = strip(read("src/menu.lua"))
  T.eq(count(m, "NotifyOnNewObject"), 1, "one watch")
  T.contains(m, "pcall(NotifyOnNewObject, WATCHED, function()")
  T.contains(m, 'local WATCHED = "/Script/Pal.PalUIWorldSettingBase"')
  T.eq(count(m, "RegisterHook"), 1, "one place registers the screen's hooks")
  local a, b, c = m:find("local f = G.find(path)", 1, true), m:find("(flags & FUNC_NATIVE) ~= 0", 1, true), m:find("pcall(RegisterHook, path", 1, true)
  T.truthy(a and b and c and a < b and b < c, "lookup, then the native-flag check, then the registration")
  T.contains(m, "local FUNC_NATIVE = 0x400")
  for _, banned in ipairs({ "LoopInGameThreadWithDelay", "ExecuteInGameThreadWithDelay", "LoopAsync", "ExecuteWithDelay", "ExecuteAsync", "RegisterCustomEvent",
    "RegisterLoadMap", "RegisterInitGameState", "UnregisterHook", "FindAllOf", "FindFirstOf", "%f[%w_]require%s*%(", "dofile", "os%.", "world%-settings" }) do
    T.falsy(m:find(banned), "menu.lua uses " .. banned)
  end
  T.falsy(m:find("\"/Script/Pal%.%w+:"), "menu.lua names a native function path")
  T.eq(count(m, "io%.open%("), 1, "the only file it looks for is its mark's picture")
  T.contains(m, 'io.open(X.root .. MARK, "rb")')
  -- what it writes to the game: its own rows' kind and step, and the two flags that tell the game the settings were edited
  T.contains(m, "row.OptionType = "); T.contains(m, "row.IsOverrideSliderStep, row.OverrideSliderStepValue = true, f.step")
  for field in m:gmatch("\n%s+menu%.([%w_]+) = ") do
    T.truthy(field == "IsEditedSettingFlag" or field == "IsEditedInCustomSetting", "menu.lua writes menu." .. field)
  end
  T.contains(m, "menu.IsEditedSettingFlag = true"); T.contains(m, "menu.IsEditedInCustomSetting = true")
  T.falsy(m:find("sliderLike%.[%w_]+ = ") or m:find("switchLike%.[%w_]+ = ") or m:find("panel%.[%w_]+ = "), "the game's own rows are read, never written")
  -- the file is written by world.lua, from a queued timer; the hook wrapper returns nothing
  T.contains(m, "if not G.later(0, function() keep(id, draft, \"the selected world\") end) then")
  T.falsy(block(m, "local ok, err = pcall(RegisterHook, path, function(...)", "if ok then hooked[path] = true"):find("%f[%w_]return%f[^%w_]"), "the hook wrapper returns")
  -- the rest of the mod does not know the screen
  each(function(f, s)
    if f ~= "Scripts/main.lua" then T.falsy(s:find("X%.menu"), f .. " reaches into menu.lua") end
    if f ~= "src/world.lua" then T.falsy(s:find("world%-settings"), f .. " names the worlds' file") end
  end)
  local main = code["Scripts/main.lua"]
  T.contains(main, "X.game.later(1000, function() X.menu.begin() end)")
  T.eq(#everyLine(main, "X%.menu", "later("), 0, "the screen's hooks are started from a timer, never from the load thread")
end)

T.test("W0 the worlds' file: read and written by world.lua alone, asked for once per raid outside any frame", function()
  local wl, b = code["src/world.lua"], code["src/boss.lua"]
  T.contains(wl, 'local path = X.root .. "world-settings.ini"')
  T.contains(wl, 'local tmp = path .. ".new"')
  T.contains(wl, "pcall(os.remove, path)")
  T.contains(wl, "G.worldId("); T.falsy(wl:gsub("G%.worldId%(", ""):find("G%.[%w_]+%("), "the one question world.lua asks the game")
  for _, var in ipairs({ "id", "key", "want", "path", "tmp" }) do
    T.falsy(wl:find("X%.log%([^\n]*%.%.%s*" .. var .. "%f[^%w_]"), "a log line of world.lua carries " .. var)
  end
  local prep = block(b, "function B.prepareRaid", "function B.computeLevel")
  local a, c = prep:find("G.later(attempt == 1 and B.DEFER_MS or B.RETRY_MS, function()", 1, true), prep:find("X.world.sync()", 1, true)
  T.truthy(a and c and a < c, "the world is asked from the queued task")
  local pr = block(code["src/negotiator.lua"], "function N.preRoll", "function N.raisePrice")
  T.contains(pr, "X.world.sync()", "the pre-roll reads the world's own chance and price percent first")
  T.falsy(code["src/hooks.lua"]:find("X%.world"), "hooks.lua asks nothing about the world")
  T.contains(code["src/game.lua"], "GetSelectedWorldSaveDirectoryName")
  T.contains(code["src/state.lua"], "R.maxStep(cfg))", "the step's cap is read when a raid counts, not once at start")
end)

T.test("RB random boss: the members are rewritten in the wave hook through G.setMemberKind alone, before the boss is placed, from a table read at start-up", function()
  local h, b, g = code["src/hooks.lua"], code["src/boss.lua"], code["src/game.lua"]
  local wave = block(h, "local function onWave(args)", "local function onDead(args)")
  local a, c = wave:find("B.turnRaid(", 1, true), wave:find("B.place(", 1, true)
  T.truthy(a and c and a < c, "the raid turns before the boss is written into slot 1")
  local turn = block(b, "function B.turnRaid", "function B.place")
  for _, banned in ipairs({ "G%.bases", "G%.players", "G%.connected", "G%.roster", "G%.targetBase", "G%.find%(", "G%.live", "evaluateGate", "computeLevel", "waveRows", "X%.rng", "rewriteMember", "setMemberLevel", "G%.later" }) do
    T.falsy(turn:find(banned), "B.turnRaid uses " .. banned)
  end
  T.contains(turn, "G.setMemberKind(")
  for name in turn:gmatch("G%.([%w_]+)%(") do
    T.truthy(name == "memberCount" or name == "memberInfo" or name == "setMemberKind" or name == "setChosenRow", "B.turnRaid calls G." .. name .. ": it touches the member array and the title only")
  end
  T.contains(turn, "R.turnPlan(X.prep.members,")
  -- the table is read once, at start-up, from the game's raid table, never from a hook frame
  local prep = block(h, "function H.prepare()", "local function contextObject")
  T.falsy(without(h, prep):find("G%.waveRows%("), "the raid table is read in H.prepare alone"); T.eq(count(b, "waveRows"), 0)
  T.contains(prep, "G.waveRows()"); T.contains(prep, "R.memberTable(rows)")
  T.contains(g, '"CharactorID_" .. k'); T.contains(g, '"Otomo_" .. k'); T.contains(g, '"Number_" .. k'); T.contains(g, '"LevelMin_" .. k')
  -- the mode is read from the config in the wave hook, in the decision and in the start-up read, and nowhere else
  T.contains(code["Scripts/main.lua"], "cfg.bossChoice")
end)

T.test("AB the alpha-number lever is gone: no alphaCount or alphaUpTo anywhere but the 'is gone, ignored' notes and the old ini conversion", function()
  T.falsy(read("README.md"):find("alphaCount%f[%W]") or read("README.md"):find("alphaUpTo%f[%W]"), "the README does not offer them")
  for line in (read("config.lua") .. "\n"):gmatch("(.-)\n") do
    if line:find("alphaCount%f[%W]") or line:find("alphaUpTo%f[%W]") then
      T.contains(line, "are gone", "config.lua names them only as gone: " .. line)
    end
  end
  for _, f in ipairs(FILES) do
    if f ~= "src/rules.lua" then
      local raw = read(f)
      T.falsy(raw:find("alphaCount%f[%W]") or raw:find("alphaUpTo%f[%W]"), f .. " does not mention the old keys")
    end
  end
  T.contains(read("src/rules.lua"), 'for _, old in ipairs({ "alphaCount", "alphaUpTo" })', "the note for an old config.lua stays")
  T.contains(read("src/rules.lua"), 'k == "alphaCount"', "the old world-settings.ini conversion stays")
end)

T.finish("test_source")
