-- test_flow_chance: the rising chance, the clan counters and the state file.
-- Needs REPRISAL_MOD and REPRISAL_TEST_TMP. Run under lua5.4 and lua. The shared setup is in flow_lib.lua.
local here = debug.getinfo(1, "S").source:gsub("^@", ""):match("^(.*)/[^/]*$") or "."
package.path = here .. "/?.lua;" .. package.path
local T = require("lib")
local M = require("mock")
local mod = assert(os.getenv("REPRISAL_MOD"), "REPRISAL_MOD not set")
local F = require("flow_lib")
local cfgSource, rowOf, world, ALL7, NOGATE, NINJA = F.cfgSource, F.rowOf, F.world, F.ALL7, F.NOGATE, F.NINJA
local bossWrites, announced, ITEMS, fileText, gateReads, gworld = F.bossWrites, F.announced, F.ITEMS, F.fileText, F.gateReads, F.gworld
local CHANCE, chanceLines, statePath, fullRaid, isBoss = F.CHANCE, F.chanceLines, F.statePath, F.fullRaid, F.isBoss

T.test("R4 the chance rises 5, 10, 15 over the raids of one clan, and goes back to 5 when a boss comes", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(CHANCE .. "\n" .. NOGATE) })
  -- the draws sit between the steps: 0.07 misses at 5% and hits at 10%; 0.12 misses at 10% and hits at 15%
  M.script({ 0.07, 0.12, 0.12, 0.30, 0.04 })
  local a = fullRaid(h, w)
  T.falsy(isBoss(h, a), "step 0, 5%: 0.07 misses")
  local b = fullRaid(h, w)
  T.falsy(isBoss(h, b), "step 1, 10%: 0.12 misses")
  local c = fullRaid(h, w)
  T.truthy(isBoss(h, c), "step 2, 15%: 0.12 hits")
  local d = fullRaid(h, w)
  T.falsy(isBoss(h, d), "back at step 0, 5%: 0.30 misses")
  local e = fullRaid(h, w)
  T.truthy(isBoss(h, e), "step 1 again, 10%: 0.04 hits")
  local steps = {}
  for _, l in ipairs(chanceLines(h)) do steps[#steps + 1] = l:match("step (%d+), (%d+)%%") end
  T.eq(#chanceLines(h), 5, "one roll per raid")
  local got = {}
  for _, l in ipairs(chanceLines(h)) do got[#got + 1] = l:match("step (%d+), (%d+%%)") .. "/" .. l:match("step (%d+)") end
  T.contains(h.logText(), "step 0, 5%: no boss this time, the clan's chance rises to 10% (step 1)")
  T.contains(h.logText(), "step 1, 10%: no boss this time, the clan's chance rises to 15% (step 2)")
  T.contains(h.logText(), "step 2, 15%: the roll says boss")
  T.contains(h.logText(), "boss placed: the clan's chance goes back to 5%")
  T.eq(#h.linesWith("goes back to 5%"), 2)
  -- the chance only ever rises one step at a time and stops at 100%
  local l = chanceLines(h)
  T.contains(l[4], "step 0, 5%", "after a boss the clan is back at the first step")
  T.contains(l[5], "step 1, 10%")
  T.eq(bossWrites() > 0, true)
end)

T.test("R4 one roll per raid: three waves roll once, a fourth fire rolls nothing", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(CHANCE .. "\n" .. NOGATE) })
  local rolls = M.script({ 0.01 })
  local inc = fullRaid(h, w)
  T.eq(rolls.calls, 1, "one draw for the whole raid")
  M.refill(inc, M.crowd(9)); h.wave(inc)
  T.eq(rolls.calls, 1)
  T.eq(#chanceLines(h), 1)
  T.eq(bossWrites(), 1)
end)

T.test("R4 two clans are counted apart", function()
  local w = M.newWorld({ items = ITEMS })
  local b1 = w.addBase({ level = 22, group = 700, pos = { x = 0.0, y = 0.0, z = 0.0 }, workers = { 43, 43, 43, 43, 43, 43, 43, 43, 43, 43 } })
  local b2 = w.addBase({ level = 22, group = 701, pos = { x = 90000.0, y = 0.0, z = 0.0 }, workers = { 43, 43, 43, 43, 43, 43, 43, 43, 43, 43 } })
  w.addPlayer({ level = 43, pos = { x = 1000.0, y = 1000.0, z = 0.0 } })
  local h = M.boot({ world = w, config = cfgSource(CHANCE .. "\n" .. NOGATE) })
  M.script({ 0.9, 0.9, 0.9, 0.07 })
  fullRaid(h, w, b1); fullRaid(h, w, b1)                   -- clan 700: two misses, now at step 2
  local other = fullRaid(h, w, b2)                          -- clan 701: its own first raid, 5%
  T.falsy(isBoss(h, other))
  local l = chanceLines(h)
  T.contains(l[1], "step 0, 5%"); T.contains(l[2], "step 1, 10%")
  T.contains(l[3], "step 0, 5%", "clan 701 starts at the first step whatever clan 700 did")
  local again = fullRaid(h, w, b1)                          -- clan 700 is at step 2, 15%: 0.07 hits
  T.contains(chanceLines(h)[4], "step 2, 15%")
  T.truthy(isBoss(h, again))
  fullRaid(h, w, b2)                                        -- clan 701 is at step 1 (one miss), unmoved by clan 700's boss
  T.contains(chanceLines(h)[5], "step 1, 10%")
end)

T.test("R4 two bases of one clan share one counter", function()
  local w = M.newWorld({ items = ITEMS })
  local b1 = w.addBase({ level = 22, group = 700, pos = { x = 0.0, y = 0.0, z = 0.0 }, workers = { 43, 43, 43, 43, 43, 43, 43, 43, 43, 43 } })
  local b2 = w.addBase({ level = 22, group = 700, pos = { x = 90000.0, y = 0.0, z = 0.0 }, workers = { 43, 43, 43, 43, 43, 43, 43, 43, 43, 43 } })
  w.addPlayer({ level = 43, pos = { x = 1000.0, y = 1000.0, z = 0.0 } })
  local h = M.boot({ world = w, config = cfgSource(CHANCE .. "\n" .. NOGATE) })
  M.script({ 0.9, 0.9, 0.9 })
  fullRaid(h, w, b1)
  fullRaid(h, w, b2)
  fullRaid(h, w, b1)
  local l = chanceLines(h)
  T.contains(l[1], "step 0, 5%"); T.contains(l[2], "step 1, 10%"); T.contains(l[3], "step 2, 15%")
end)

T.test("R4 a restart keeps the step: the file is written from a timer and read once at the next start", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(CHANCE .. "\n" .. NOGATE) })
  T.contains(h.logText(), "chance state: no state file yet, every clan starts at the first step (5%)")
  M.script({ 0.9, 0.9 })
  fullRaid(h, w); fullRaid(h, w)
  M.runOnce()
  local text = fileText(statePath(h))
  T.truthy(text, "the state file is there")
  T.contains(text, "reprisal-state v1\n700:7:7:7=2\nend\n")
  T.eq(fileText(statePath(h) .. ".new"), nil, "no half-written file is left beside it")
  -- the server restarts: the same mod folder, a new process
  local w2 = world()
  local h2 = M.boot({ world = w2, reuse = h.dir })
  T.contains(h2.logText(), "chance state: read 1 clan counter(s) above the first step from reprisal-state.txt")
  M.script({ 0.9 })
  fullRaid(h2, w2)
  T.contains(chanceLines(h2)[#chanceLines(h2)], "step 2, 15%", "the third raid of the clan, after the restart")
  -- a boss resets it, and the reset is kept too
  M.script({ 0.01 })
  fullRaid(h2, w2)
  M.runOnce()
  T.contains(fileText(statePath(h2)), "reprisal-state v1\nend\n", "the clan is back at the first step: no line for it")
  local h3 = M.boot({ world = world(), reuse = h.dir })
  T.contains(h3.logText(), "read 0 clan counter(s)")
end)

T.test("R4 the state file is written from a queued timer, never inside a hook frame", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(CHANCE .. "\n" .. NOGATE) })
  M.script({ 0.9 })
  local inc = announced(h, w, NINJA, M.crowd(5))
  M.runOnce()
  local before = #M.opened
  h.fire(M.WAVE_PATH, inc)                                   -- the frame where the roll happens and the counter moves
  T.eq(#h.linesWith("boss chance: step 0"), 1, "the roll ran in the frame")
  for i = before + 1, #M.opened do T.falsy(M.opened[i].path:find("reprisal%-state"), "the frame opened " .. M.opened[i].path) end
  T.eq(fileText(statePath(h)), nil, "nothing is written yet")
  local renames = #M.renames
  M.runOnce(0)
  T.truthy(fileText(statePath(h)), "the queued timer wrote it")
  T.eq(#M.renames, renames + 1, "write beside, then rename")
  T.eq(M.renames[#M.renames].from, statePath(h) .. ".new")
  for _, ms in ipairs(M.delays) do T.eq(math.type(ms), "integer") end
  -- two changes before the timer runs ride on one write
  local w2 = world()
  local h2 = M.boot({ world = w2, config = cfgSource(CHANCE .. "\n" .. NOGATE) })
  M.script({ 0.9, 0.9 })
  local x, y = announced(h2, w2, NINJA, M.crowd(5)), announced(h2, w2, NINJA, M.crowd(5))
  M.runOnce()
  h2.fire(M.WAVE_PATH, x); h2.fire(M.WAVE_PATH, y)
  local r2 = #M.renames
  M.runOnce(0)
  T.eq(#M.renames, r2 + 1, "one write for two changes")
  T.contains(fileText(statePath(h2)), "700:7:7:7=2")
end)

T.test("R4 the rename onto an existing file fails (Windows rules): remove, then rename; the file is whole", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(CHANCE .. "\n" .. NOGATE), winRename = true })
  M.script({ 0.9, 0.9 })
  fullRaid(h, w)
  T.contains(fileText(statePath(h)), "700:7:7:7=1")
  local before = #M.renames
  fullRaid(h, w)
  T.contains(fileText(statePath(h)), "700:7:7:7=2", "the second write replaced the first")
  T.eq(#M.renames - before, 2, "the first rename was refused, the second went through after the remove")
  T.eq(fileText(statePath(h) .. ".new"), nil)
  T.notContains(h.logText(), "NOT saved")
end)

T.test("R4 a rename that never works: the failure is said once, the counter lives on, the data waits in the .new file", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(CHANCE .. "\n" .. NOGATE), winRename = "always" })
  M.script({ 0.9, 0.9 })
  fullRaid(h, w); fullRaid(h, w)
  T.eq(#h.linesWith("chance state NOT saved"), 1, "said once, not at every change")
  T.contains(chanceLines(h)[2], "step 1, 10%", "the counter went on in memory")
  T.eq(fileText(statePath(h)), nil)
  T.contains(fileText(statePath(h) .. ".new"), "700:7:7:7=2")
  -- the next start finds the data in the .new file
  local h2 = M.boot({ world = world(), reuse = h.dir })
  T.contains(h2.logText(), "read 1 clan counter(s) above the first step from reprisal-state.txt.new")
end)

T.test("R4 a missing or broken state file: every clan starts at the first step, with a log line", function()
  local broken = {
    { "garbage", "this is not a state file" },
    { "no tail", "reprisal-state v1\n700:7:7:7=2\n" },
    { "a bad line", "reprisal-state v1\n700:7:7:7=two\nend\n" },
    { "binary", "\0\1\2\3" },
    { "empty", "" },
  }
  for _, c in ipairs(broken) do
    local w = world()
    local h = M.boot({ world = w, config = cfgSource(CHANCE .. "\n" .. NOGATE), prepare = function(dir)
      local f = assert(io.open(dir .. "/reprisal-state.txt", "wb")); f:write(c[2]); f:close()
    end })
    T.contains(h.logText(), "chance state: reprisal-state.txt is broken", c[1])
    T.contains(h.logText(), "every clan starts at the first step (5%)", c[1])
    M.script({ 0.9 })
    fullRaid(h, w)
    T.contains(chanceLines(h)[1], "step 0, 5%", c[1] .. ": the first raid starts at the first step")
    M.runOnce()
    T.contains(fileText(statePath(h)), "700:7:7:7=1", c[1] .. ": the broken file is replaced by a good one")
  end
end)

T.test("R7 a raid that takes no roll still counts: no draw, no boss, and its clan one step up, once, whatever the reason", function()
  local cases = {
    { "no boss for the faction", function(w) return NINJA, "", nil end, "cfg.bosses = { Hunter = 'GYM_ElecPanda' }", nil, "no boss for its faction" },
    { "a monster group", function(w) return rowOf(w, "Invader_Group_Monster_Grade3_Basic") end, "", nil, "a raid of Pals" },
    { "a level below the boss's minimum", function() return NINJA end, "cfg.minBossLevel = { GYM_MoonQueen = 60 }", nil, "not eligible" },
    { "no online member has beaten the boss (the gate)", function() return NINJA end, "cfg.requireBeaten = true", { towers = {} }, "not eligible" },
    { "the gate cannot be read", function() return NINJA end, "cfg.requireBeaten = true", { recordFail = "record" }, "not eligible" },
  }
  for _, c in ipairs(cases) do
    local w = world()
    local pl = c[4]
    if pl then for _, p in ipairs(w.players) do p.setTowers({}) end end
    if pl and pl.recordFail then w = M.newWorld({ items = ITEMS }); w.addBase({ level = 22, pos = { x = 0.0, y = 0.0, z = 0.0 }, workers = { 43, 43, 43, 43, 43, 43, 43, 43, 43, 43 } }); w.addPlayer({ level = 43, pos = { x = 1000.0, y = 1000.0, z = 0.0 }, recordFail = "record" }) end
    local row = c[2](w)
    local h = M.boot({ world = w, config = cfgSource(CHANCE .. "\n" .. (c[4] and "cfg.requireBeaten = true" or NOGATE) .. "\n" .. c[3]) })
    local rolls = M.script({ 0.0 })
    local inc = row == NINJA and fullRaid(h, w) or nil
    if not inc then
      local m = announced(h, w, row, M.crowd(5, "SheepBall", 20))
      h.wave(m)
      for _, n in ipairs({ 7, 9 }) do M.refill(m, M.crowd(n, "SheepBall", 20)); h.wave(m) end
    end
    M.runOnce()
    T.eq(#chanceLines(h), 0, c[1] .. ": no roll line")
    T.eq(rolls.calls, 0, c[1] .. ": no draw")
    T.eq(bossWrites(), 0, c[1] .. ": no boss")
    T.eq(#h.linesWith("raid counted ("), 1, c[1] .. ": three waves, one count")
    T.contains(h.logText(), "raid counted (" .. c[5] .. "): the clan's chance rises from 5% to 10% (step 1)", c[1])
    T.contains(fileText(statePath(h)) or "", "reprisal-state v1\n700:7:7:7=1\nend\n", c[1] .. ": the clan is one step up, in the file")
    T.eq(#h.linesWith("chance state saved"), 1, c[1])
  end
end)

T.test("R7 a non-eligible raid between two eligible ones raises the clan's step like any raid", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(CHANCE .. "\n" .. NOGATE .. "\ncfg.bosses = { Ninja = 'GYM_MoonQueen', Hunter = 'GYM_ElecPanda' }\ncfg.minBossLevel = { GYM_MoonQueen = 40, GYM_ElecPanda = 90 }") })
  M.script({ 0.9, 0.9 })
  fullRaid(h, w)                                             -- eligible, a miss: step 1 next
  local hunter = announced(h, w, rowOf(w, "Invader_Group_NPC_Grade1_Hunter"), M.crowd(6, "Hunter_Bat", 10))
  h.wave(hunter)                                             -- level 52 is below Zoe's 90 here: not eligible
  T.contains(h.logText(), "raid not eligible: boss level 52 is below the minimum 90 of GYM_ElecPanda")
  fullRaid(h, w)
  T.contains(h.logText(), "raid counted (not eligible): the clan's chance rises from 10% to 15% (step 2)")
  local l = chanceLines(h)
  T.eq(#l, 2); T.contains(l[2], "step 2, 15%", "the raid in between counted: a miss, a raid with no roll, then 15%")
end)

T.test("R7 PK's dozen: raids of Pals and gated raids raise the chance, the next eligible raid rolls at it, a boss puts it back to 5%", function()
  local w, base, ps = gworld({ { towers = {} } })           -- one online member who has beaten nothing yet
  local h = M.boot({ world = w, config = cfgSource(CHANCE) })
  local PALS = rowOf(w, "Invader_Group_Monster_Grade3_Basic")
  local rolls = M.script({ 0.30, 0.20 })
  local function pals()
    local m = announced(h, w, PALS, M.crowd(5, "SheepBall", 20))
    h.wave(m)
    for _, n in ipairs({ 7, 9 }) do M.refill(m, M.crowd(n, "SheepBall", 20)); h.wave(m) end
    return m
  end
  pals(); pals()                                            -- 5% -> 10% -> 15%
  fullRaid(h, w)                                            -- ninjas, Saya not beaten: no roll, 15% -> 20%
  T.eq(rolls.calls, 0, "nothing rolled so far")
  T.eq(#h.linesWith("raid counted (a raid of Pals)"), 2, "one count per raid of Pals, whatever its waves")
  T.contains(h.logText(), "raid counted (not eligible): the clan's chance rises from 15% to 20% (step 3)")
  ps[1].setTowers({ SakurajimaBoss = true })                 -- he beats Saya
  pals()                                                    -- 20% -> 25%
  local a = fullRaid(h, w)                                  -- eligible: rolls at 25%, 0.30 misses, 25% -> 30%
  T.falsy(isBoss(h, a))
  T.contains(chanceLines(h)[1], "step 4, 25%: no boss this time, the clan's chance rises to 30% (step 5)")
  local b = fullRaid(h, w)                                  -- rolls at 30%, 0.20 hits
  T.truthy(isBoss(h, b), "the boss comes")
  T.contains(chanceLines(h)[2], "step 5, 30%: the roll says boss")
  T.contains(h.logText(), "boss placed: the clan's chance goes back to 5%")
  M.runOnce()
  T.contains(fileText(statePath(h)), "reprisal-state v1\nend\n", "back at the first step: no line for the clan")
  pals()
  T.contains(h.logText(), "raid counted (a raid of Pals): the clan's chance rises from 5% to 10% (step 1)", "and it starts to rise again")
  T.eq(rolls.calls, 2, "two eligible raids, two draws")
end)

T.test("R7 a raid of Pals is counted in the wave frame from plain values, and the file is written by the timer", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(CHANCE) })
  local m = announced(h, w, rowOf(w, "Invader_Group_Monster_Grade3_Basic"), M.crowd(5, "SheepBall", 20))
  local before = #M.opened
  local reads = gateReads(function() h.fire(M.WAVE_PATH, m) end)
  T.eq(reads, 0, "no clan and no record read in the frame")
  T.eq(#h.linesWith("raid counted (a raid of Pals)"), 1, "counted in the frame")
  for i = before + 1, #M.opened do T.falsy(M.opened[i].path:find("reprisal%-state"), "the frame opened " .. M.opened[i].path) end
  T.eq(fileText(statePath(h)), nil, "nothing is written yet")
  M.runOnce(0)
  T.contains(fileText(statePath(h)), "700:7:7:7=1")
  T.eq(#M.writes, 0, "a raid of Pals is never written to")
end)

T.test("R7 a raid of Pals whose OnInitialized did not fire counts on the shared counter, and the log says so", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(CHANCE) })
  local m = w.newIncident({ row = rowOf(w, "Invader_Group_Monster_Grade3_Basic"), members = M.crowd(5, "SheepBall", 20) })
  for _, n in ipairs({ 5, 7, 9 }) do M.refill(m, M.crowd(n, "SheepBall", 20)); h.wave(m) end
  T.eq(#h.linesWith("raid counted (a raid of Pals)"), 1, "three waves, one count")
  T.eq(#h.linesWith("the shared \"unknown clan\" counter is used"), 1)
  M.runOnce()
  T.contains(fileText(statePath(h)), "reprisal-state v1\nunknown=1\nend\n")
end)

T.test("R7 a raid counted as not eligible that becomes eligible at a later wave rolls at the chance it started with, counted once", function()
  local w = M.newWorld({ items = ITEMS })
  w.addBase({ level = 0, pos = { x = 0.0, y = 0.0, z = 0.0 }, workers = {} })
  local p = w.addPlayer({ level = 5, pos = { x = 1000.0, y = 1000.0, z = 0.0 } })
  local h = M.boot({ world = w, config = cfgSource(NOGATE .. "\n" .. CHANCE .. "\ncfg.minBossLevel = { GYM_MoonQueen = 55 }") })
  local rolls = M.script({ 0.07, 0.99 })
  local inc = announced(h, w, NINJA, M.crowd(5))             -- level 20 (the floor) at the start: below Saya's 55
  rawget(p.char, "_p").CharacterParameterComponent = M.newObject("PalCharacterParameterComponent", { GetLevel = function() return 60 end })
  h.wave(inc)                                                -- the frame says "not eligible" and counts; the refresh then reads level 60
  T.contains(h.logText(), "raid not eligible: boss level 20 is below the minimum 55 of GYM_MoonQueen: no roll")
  T.contains(h.logText(), "raid counted (not eligible): the clan's chance rises from 5% to 10% (step 1)")
  T.eq(rolls.calls, 1, "eligible after the refresh: one draw")
  T.contains(chanceLines(h)[1], "step 0, 5%: no boss this time, the clan's chance rises to 10% (step 1)", "0.07 misses the 5% this raid started with")
  M.refill(inc, M.crowd(7)); h.wave(inc)
  M.refill(inc, M.crowd(9)); h.wave(inc)
  T.falsy(isBoss(h, inc))
  T.eq(#h.linesWith("raid counted ("), 1, "never counted a second time")
  M.runOnce()
  T.contains(fileText(statePath(h)), "700:7:7:7=1", "one raid, one step")
  fullRaid(h, w)
  T.contains(chanceLines(h)[2], "step 1, 10%", "the next raid rolls one step up, not two")
end)

T.test("R7 the roll line shows the draw and what a boss needed; a certain roll says no draw was made", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(CHANCE .. "\n" .. NOGATE) })
  M.script({ 0.0712, 0.0999 })
  fullRaid(h, w); fullRaid(h, w)
  local l = chanceLines(h)
  T.contains(l[1], "(step 1) | drew 0.071, a boss needs less than 0.050")
  T.contains(l[2], "the roll says boss, it comes at the last wave | drew 0.100, a boss needs less than 0.100", "0.0999 is below 10%: a hit, shown rounded")
  local w2 = world()
  local h2 = M.boot({ world = w2, config = cfgSource(NOGATE) })   -- the tests' chance of 1
  fullRaid(h2, w2)
  T.contains(chanceLines(h2)[1], "the roll says boss, it comes at the last wave | no draw, the chance decides alone")
end)

T.test("R7 with no boss switched on nothing is counted; a negotiator visit never counts", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(CHANCE .. "\ncfg.bosses = {}") })
  local m = w.newIncident({ row = rowOf(w, "Invader_Group_Monster_Grade3_Basic"), members = M.crowd(5, "SheepBall", 20) })
  M.refill(m, M.crowd(5, "SheepBall", 20)); h.wave(m)
  fullRaid(h, w)
  M.runOnce()
  T.eq(#h.linesWith("raid counted"), 0)
  T.eq(fileText(statePath(h)), nil, "no boss can ever come: no counter, no file")
  local w2 = world()
  local h2 = M.boot({ world = w2, config = cfgSource(CHANCE) })
  local v = w2.newIncident({ row = NINJA, members = M.crowd(1), invaderType = 2 })
  h2.init(v); h2.wave(v)
  M.runOnce()
  T.eq(#h2.linesWith("raid counted"), 0, "a visit is not a raid")
  T.eq(fileText(statePath(h2)), nil)
end)

T.test("R7 the chance at its cap: a raid still counts once, and the line says it stays", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource("cfg.chanceStart = 0.9\ncfg.chanceStep = 0.05\ncfg.minBossLevel = { GYM_MoonQueen = 99 }") })
  for i = 1, 4 do fullRaid(h, w) end                         -- 90 -> 95 -> 100, then it stays
  T.contains(h.logText(), "raid counted (not eligible): the clan's chance rises from 95% to 100% (step 2)")
  T.eq(#h.linesWith("raid counted (not eligible): the clan's chance stays at 100% (step 2)"), 2)
  M.runOnce()
  T.contains(fileText(statePath(h)), "700:7:7:7=2")
end)

T.test("R4 a roll that said boss but whose write could not be made counts as an eligible raid without a boss", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(ALL7 .. "\n" .. NOGATE .. "\ncfg.chanceStart = 0.5\ncfg.chanceStep = 0.05") })
  M.script({ 0.1 })
  local inc = announced(h, w, rowOf(w, "Invader_Group_NPC_Grade1_Hunter"), {})   -- an empty member array
  h.wave(inc)
  T.contains(h.logText(), "the roll says boss")
  T.contains(h.logText(), "boss NOT placed: the member array is empty")
  T.contains(h.logText(), "the roll said boss but none was placed: the clan's chance was raised to 55% (step 1)")
  M.runOnce()
  T.contains(fileText(statePath(h)), "700:7:7:7=1")
end)

T.test("R4 a roll that said boss, then a raid that ends before its boss wave, raises the clan one step", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(CHANCE .. "\n" .. NOGATE) })
  M.script({ 0.01, 0.99 })
  local inc = announced(h, w, NINJA, M.crowd(5))
  h.wave(inc)                                                -- wave 1 of 3: the roll says boss; the raid then ends
  T.contains(h.logText(), "the roll says boss")
  T.eq(bossWrites(), 0)
  M.runOnce()
  T.contains(fileText(statePath(h)), "700:7:7:7=1", "the step went up at the roll, not at the boss wave")
  fullRaid(h, w)                                             -- the clan's next raid
  local l = chanceLines(h)
  T.contains(l[#l], "step 1, 10%", "an eligible raid that got no boss raised the clan one step")
end)

T.test("R4 a roll that said boss, then a server restart before the boss wave, keeps the raised step", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(CHANCE .. "\n" .. NOGATE) })
  M.script({ 0.01 })
  local inc = announced(h, w, NINJA, M.crowd(5))
  h.wave(inc)
  M.runOnce()                                                -- the state is written; the process then dies (the hit lived in memory only)
  local w2 = world()
  local h2 = M.boot({ world = w2, reuse = h.dir })
  M.script({ 0.99 })
  fullRaid(h2, w2)
  local l = chanceLines(h2)
  T.contains(l[#l], "step 1, 10%", "after the restart the clan is one step up")
end)

T.test("R4 a roll that said boss and a boss placed puts the clan back to the first step, the early raise included", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(CHANCE .. "\n" .. NOGATE) })
  M.script({ 0.01, 0.99 })
  fullRaid(h, w)                                             -- 5%: hit, boss placed
  T.eq(bossWrites(), 1)
  M.runOnce()
  T.contains(fileText(statePath(h)), "reprisal-state v1\nend\n", "no counter kept after a boss")
  fullRaid(h, w)
  local l = chanceLines(h)
  T.contains(l[#l], "step 0, 5%")
  T.eq(#h.linesWith("none was placed"), 0)
end)

T.test("RV3 a preparation finishing after the raid's last wave never rolls (one-wave raid, the 3 s retry runs late)", function()
  local w = M.newWorld({ items = ITEMS })
  w.addPlayer({ level = 50, pos = { x = 1000.0, y = 1000.0, z = 0.0 } })
  local h = M.boot({ world = w, config = cfgSource(ALL7 .. "\n" .. NOGATE .. "\n" .. CHANCE) })
  local rolls = M.script({ 0.0 })
  local inc = w.newIncident({ lateRow = true, members = {} })
  h.init(inc)                                                -- announced with no base yet: the early preparation fails at 0 ms
  w.addBase({ level = 22, pos = { x = 0.0, y = 0.0, z = 0.0 }, workers = { 43, 43, 43, 43, 43, 43, 43, 43, 43, 43 } })
  M.choose(inc, rowOf(w, "Invader_Group_NPC_Grade1_Hunter"))
  local run = M.runOnce
  M.runOnce = function() return 0 end                        -- M.refill runs every pending timer: here the 3 s retry must wait
  M.refill(inc, M.crowd(6, "Hunter_Bat", 10))
  M.runOnce = run
  T.eq(#M.once, 1, "the 3 s retry is still pending")
  h.wave(inc)                                                -- the raid's only wave; the retry has not run
  T.eq(h.members(inc)[1], "Hunter_Bat/10/no")
  run()                                                      -- the retry runs now, after the raid's only wave
  T.eq(rolls.calls, 0, "no late roll")
  T.eq(bossWrites(), 0)
  T.eq(#chanceLines(h), 0)
  T.eq(#h.linesWith("raid counted (no answer by its last wave)"), 1, "the raid counted at its only wave, once")
  T.contains(fileText(statePath(h)) or "", "reprisal-state v1\nunknown=1\nend\n", "its clan was not read by then: the shared counter took the step")
end)

T.test("R4 the chance stops at 100%: a certain roll draws nothing, and a boss resets it", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(NOGATE .. "\ncfg.chanceStart = 0.9\ncfg.chanceStep = 0.05") })
  local rolls = M.script({ 0.99, 0.99, 0.99, 0.99 })
  fullRaid(h, w)                                             -- 90%: 0.99 misses
  fullRaid(h, w)                                             -- 95%: 0.99 misses
  fullRaid(h, w)                                             -- 100%: no draw at all
  T.eq(rolls.calls, 2, "a chance of 1 draws nothing")
  T.contains(chanceLines(h)[3], "step 2, 100%")
  T.eq(bossWrites(), 1)
  fullRaid(h, w)                                             -- back at 90%
  T.contains(chanceLines(h)[4], "step 0, 90%")
end)

T.test("R4 the clan cannot be read: the shared \"unknown clan\" counter is used, and the log says so", function()
  local w = M.newWorld({ items = ITEMS })
  local b = w.addBase({ level = 22, group = false, pos = { x = 0.0, y = 0.0, z = 0.0 }, workers = { 43, 43, 43, 43, 43, 43, 43, 43, 43, 43 } })
  w.addPlayer({ level = 43, pos = { x = 1000.0, y = 1000.0, z = 0.0 } })
  local h = M.boot({ world = w, config = cfgSource(CHANCE .. "\n" .. NOGATE) })
  M.script({ 0.9, 0.9 })
  fullRaid(h, w); fullRaid(h, w)
  T.eq(#h.linesWith("the shared \"unknown clan\" counter is used"), 2)
  T.eq(#h.linesWith("the raided clan cannot be read ("), 2, "the line names the raid's clan")
  T.contains(chanceLines(h)[2], "step 1, 10%")
  M.runOnce()
  T.contains(fileText(statePath(h)), "reprisal-state v1\nunknown=2\nend\n")
  -- with the gate on, an unreadable clan is an unreadable gate: not eligible, no roll; the raid counts on the shared counter
  local h2 = M.boot({ world = w, config = cfgSource(CHANCE) })
  fullRaid(h2, w)
  T.eq(#chanceLines(h2), 0)
  T.eq(#h2.linesWith("raid counted (not eligible)"), 1)
end)

T.test("R4 no player name, id, address or clan key in any chance line, any print or the log", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(CHANCE .. "\n" .. NOGATE) })
  M.script({ 0.9, 0.01 })
  fullRaid(h, w); fullRaid(h, w)
  h.wave(announced(h, w, rowOf(w, "Invader_Group_Monster_Grade3_Basic"), M.crowd(5, "SheepBall", 20)))   -- a raid that only counts
  T.eq(#h.linesWith("raid counted (a raid of Pals)"), 1)
  M.runOnce()
  local all = h.logText() .. "\n" .. table.concat(M.printed, "\n")
  for _, secret in ipairs({ "700:7:7:7", "700, B", "SecretPlayerName", "SecretAccount", "9:9:9:9", "reprisal-state.txt.new" }) do
    if secret ~= "reprisal-state.txt.new" then T.notContains(all, secret) end
  end
  T.contains(all, "step 0, 5%")
  T.contains(fileText(statePath(h)) or "", "reprisal-state v1", "the file is the one place that holds the key")
end)

T.test("R4 a step never goes above the cap: at 100% a raid that gets no boss stays at the last step", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(ALL7 .. "\n" .. NOGATE .. "\ncfg.chanceStart = 0.9\ncfg.chanceStep = 0.05") })
  for i = 1, 3 do
    local inc = announced(h, w, rowOf(w, "Invader_Group_NPC_Grade1_Hunter"), {})   -- an empty member array: no boss can be written
    h.wave(inc)
  end
  local l = h.linesWith("the roll said boss but none was placed")
  T.eq(#l, 3)
  T.contains(l[1], "raised to 95% (step 1)"); T.contains(l[2], "raised to 100% (step 2)"); T.contains(l[3], "raised to 100% (step 2)")
  M.runOnce()
  T.contains(fileText(statePath(h)), "700:7:7:7=2")
end)

T.test("R4 the state holds at most 500 clans: one more is said and stays at the first step", function()
  local w = world()
  local h = M.boot({ world = w, config = cfgSource(CHANCE .. "\n" .. NOGATE), prepare = function(dir)
    local t = { "reprisal-state v1" }
    for i = 1, 500 do t[#t + 1] = i .. ":0:0:0=3" end
    t[#t + 1] = "end"
    local f = assert(io.open(dir .. "/reprisal-state.txt", "wb")); f:write(table.concat(t, "\n") .. "\n"); f:close()
  end })
  T.contains(h.logText(), "read 500 clan counter(s)")
  M.script({ 0.9, 0.9 })
  fullRaid(h, w); fullRaid(h, w)
  T.eq(#h.linesWith("chance state is full (500 clans)"), 1, "said once")
  T.contains(chanceLines(h)[2], "step 0, 5%", "the new clan cannot rise")
  M.runOnce()
  local text = fileText(statePath(h))
  local n = 0
  for _ in text:gmatch("=3\n") do n = n + 1 end
  T.eq(n, 500); T.notContains(text, "700:7:7:7")
end)

T.finish("test_flow_chance")
