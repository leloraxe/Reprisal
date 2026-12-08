-- test_flow_waves: the waves are the game's own: nothing writes WaveMax.
-- Needs REPRISAL_MOD and REPRISAL_TEST_TMP. Run under lua5.4 and lua. The shared setup is in flow_lib.lua.
local here = debug.getinfo(1, "S").source:gsub("^@", ""):match("^(.*)/[^/]*$") or "."
package.path = here .. "/?.lua;" .. package.path
local T = require("lib")
local M = require("mock")
local mod = assert(os.getenv("REPRISAL_MOD"), "REPRISAL_MOD not set")
local F = require("flow_lib")
local cfgSource, rowOf, world, ALL7, raid, announced = F.cfgSource, F.rowOf, F.world, F.ALL7, F.raid, F.announced
local RANDOM, ALL_BEATEN, G5, aworld, aboot, TWO = F.RANDOM, F.ALL_BEATEN, F.G5, F.aworld, F.aboot, F.TWO

-- A raid's PalInvaderInfo stands in the world as a witness (w.infoWrites lists every write to it). The game ends a raid at its table's
-- last wave and sends none beyond it, so the boss goes in that wave (seen live twice, 2026-12-06: a 5th wave planned for a 4-wave
-- group never came, and with it no boss).
local function waveRaid(h, w, counts)
  local inc = raid(w)
  local seen = {}
  for i, n in ipairs(counts) do
    M.refill(inc, M.crowd(n)); h.wave(inc); seen[i] = h.members(inc)
  end
  return inc, seen
end

T.test("NW a tower boss raid: the boss in the group's own last wave, no draw, nothing written to the raid's info, even with an old waveChange = true in config.lua", function()
  local w = world()
  local info = w.addInvaderInfo({ asManager = true })
  local h = M.boot({ world = w, config = cfgSource("cfg.waveChange = true") })
  T.notContains(h.logText(), "waveChange")
  T.eq(#h.linesWith("config:"), 1)
  local c = M.script({ 0.9 })
  local _, seen = waveRaid(h, w, { 5, 7, 9 })
  T.eq(c.calls, 0, "no draw")
  T.eq(#w.infoWrites, 0); T.eq(rawget(info, "_p").WaveMax, 3)
  T.falsy(seen[2][1]:match("^GYM_"), "no boss before the last wave")
  T.eq(seen[3][1], "GYM_MoonQueen/52/no")
  T.eq(#h.linesWith("waves:"), 0)
  T.eq(#h.linesWith("boss AFTER write"), 1)
end)

T.test("NW a random-mode boss raid: turned to the boss's clan through the game's last wave, which takes the boss; nothing written to the raid's info", function()
  local w = world()
  local info = w.addInvaderInfo({ asManager = true })
  local h = M.boot({ world = w, config = cfgSource(ALL7 .. "\n" .. RANDOM .. "\ncfg.negotiator = 'on'\ncfg.bossCancelPercent = 100") })
  M.script({ 0.0, 0.3 })   -- the boss (the first of the sorted list: Victor, the Labmen), then the roll
  local inc, seen = waveRaid(h, w, { 5, 7, 9 })
  T.eq(#w.infoWrites, 0); T.eq(rawget(info, "_p").WaveMax, 3)
  T.eq(seen[3][1], "GYM_BlackGriffon/52/no", "the boss in the game's last wave")
  T.contains(h.logText(), "raid turned to Labman: wave 3, ")
  T.eq(#h.linesWith("raid turned to Labman"), 2, "from the wave of the choice (2) to the last (3)")
  T.eq(h.arrayGrew(inc), 0)
  T.eq(#h.linesWith("is beyond the group's own"), 0)
end)

T.test("NW an alpha raid of a 5-wave group: the alpha in wave 4 as before, wave 5 still comes, the game's own count is never written", function()
  local w = aworld({ { alphas = ALL_BEATEN } })
  local info = w.addInvaderInfo({ asManager = true, waveMax = 5 })
  local h = aboot(w, "")
  M.script({ 0.34 })
  local inc = announced(h, w, rowOf(w, G5), M.crowd(5, "LizardMan", 20))
  h.wave(inc)
  local seen = {}
  for n = 6, 9 do M.refill(inc, M.crowd(n, "LizardMan", 20)); h.wave(inc); seen[n - 5] = h.members(inc) end
  T.eq(#w.infoWrites, 0); T.eq(rawget(info, "_p").WaveMax, 5)
  T.eq(seen[3][1], TWO, "the alpha in wave 4"); T.falsy(seen[4][1]:match("^BOSS_"), "wave 5 is the group's own")
  T.eq(#h.linesWith("alphas placed"), 1)
  T.contains(h.logText(), "wave 5/5 of " .. G5 .. " (Pals), LAST WAVE")
  T.eq(#h.linesWith("waves:"), 0)
end)

T.finish("test_flow_waves")
