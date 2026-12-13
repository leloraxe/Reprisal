-- test_flow_page: the World Settings page (the eighteen rows).
-- Needs REPRISAL_MOD and REPRISAL_TEST_TMP. Run under lua5.4 and lua. The shared setup is in flow_lib.lua.
local here = debug.getinfo(1, "S").source:gsub("^@", ""):match("^(.*)/[^/]*$") or "."
package.path = here .. "/?.lua;" .. package.path
local T = require("lib")
local M = require("mock")
local mod = assert(os.getenv("REPRISAL_MOD"), "REPRISAL_MOD not set")
local F = require("flow_lib")
local cfgSource, world, NOGATE, fileText, gworld, CHANCE = F.cfgSource, F.world, F.NOGATE, F.fileText, F.gworld, F.CHANCE
local fullRaid, isBoss, WORLD_ID, withWorld, iniOf, writeIni = F.fullRaid, F.isBoss, F.WORLD_ID, F.withWorld, F.iniOf, F.writeIni

local OTHER_ID = "BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB"

local function iniPath(h) return h.dir .. "/world-settings.ini" end

-- a booted mod and the title menu's World Settings screen, its classes loaded unless opts.load is false
local function page(opts)
  opts = opts or {}
  local w = opts.world or withWorld(world(), opts.running or OTHER_ID)
  local h = M.boot({ world = w, config = opts.config or cfgSource(CHANCE), prepare = opts.prepare })
  local s = M.settingsScreen(w, h, opts.screen)
  if opts.load ~= false then s.load() end
  return h, s, w
end

local function optionOf(r) return rawget(r.obj, "_p").OptionType end

-- the list in order: g1, g2... for the game's rows, R for Enable Raid Events, C for its caution text, m1..m18 for ours
local function order(s)
  local out = {}
  for _, r in ipairs(s.children) do
    if r == s.switchLike then out[#out + 1] = "R" elseif r == s.caution then out[#out + 1] = "C"
    else
      for i, o in ipairs(s.own) do if r == o then out[#out + 1] = "g" .. i end end
      for i, m in ipairs(s.rows()) do if r == m then out[#out + 1] = "m" .. i end end
    end
  end
  return table.concat(out, " ")
end

T.test("M1 the screen is watched for from the first tick; its nine hooks are registered when the game loads it, once", function()
  local w = withWorld(world(), WORLD_ID)
  local h = M.boot({ world = w, noTick = true })
  T.eq(#M.notifies, 0, "nothing is asked of the loader from the load thread")
  M.runOnce()
  T.eq(#M.notifies, 1, "one watch, for the World Settings screen")
  local regs = #M.hookRegs
  T.eq(regs, 4, "the three raid hooks and the fight-back hook, and none of the screen's: its classes are not loaded")
  local s = M.settingsScreen(w, h)
  s.load()
  T.eq(#M.hookRegs - regs, 9)
  for _, path in ipairs(M.SCREEN_PATHS) do T.truthy(w.hooks[path] and #w.hooks[path] == 1, path) end
  for _, fn in ipairs(M.notifies) do fn(s.outer) end          -- the game makes the screen again
  T.eq(#M.hookRegs - regs, 9, "each hook is registered once")
  T.eq(#M.forbidden, 0)
  T.eq(M.registerFailures, 0, "no registration was tried on a function that is not loaded")
  T.eq(#h.linesWith("World Settings"), 0, "nothing to say until a world is shown")
end)

T.test("M2 a world with no settings of its own: eighteen rows under Enable Raid Events, showing config.lua's values", function()
  local h, s = page()
  local res = s.open(WORLD_ID, false)
  T.eq(res.n, 0, "the hook callback returns nothing")
  local rows = s.rows()
  T.eq(#rows, 18); T.eq(s.created, 18)
  T.eq(#s.children, 23)
  T.eq(order(s), "g1 g2 R m1 m2 m3 m4 m5 m6 m7 m8 m9 m10 m11 m12 m13 m14 m15 m16 m17 m18 g3 g4", "under Enable Raid Events, the game's rows in their order")
  local titles = { "Reprisal: Boss chance after a boss raid", "Reprisal: Chance gained per raid", "Reprisal: Highest boss level",
    "Reprisal: Boss level bonus", "Reprisal: Only bosses you have beaten", "Reprisal: Boss raid message", "Reprisal: Boss raid cancel price", "Reprisal: Random boss",
    "Reprisal: Alpha chance per raid of Pals", "Reprisal: Alphas per raid", "Reprisal: Up to that many alphas", "Reprisal: Alphas from any region", "Reprisal: Escort at your level", "Reprisal: Enhanced raid chance", "Reprisal: Raiders in an enhanced raid", "Reprisal: Enhanced raid grows with your base", "Reprisal: Raiders fight back", "Reprisal: Loot bonus" }
  for i, t in ipairs(titles) do
    T.eq(rows[i].title.text, t)
    T.truthy(type(rows[i].tip) == "string" and #rows[i].tip > 20, "row " .. i .. " has a tooltip")
    T.eq(rows[i].padding.Left, 8); T.eq(rows[i].padding.Top, 4)
  end
  T.eq(rows[1].value.text, "5%"); T.eq(rows[2].value.text, "5%"); T.eq(rows[3].value.text, "100")
  T.eq(rows[7].value.text, "300%", "the seventh row: the cancel price of a boss raid, 300% by default")
  T.eq(table.concat(rows[7].setups[1], ","), "300,100,1000"); T.eq(rawget(rows[7].obj, "_p").OverrideSliderStepValue, 10)
  T.truthy(rows[7].tip:find("100%-1000%%") and rows[7].tip:find("300%%"), "its tooltip names the range and the default")
  T.eq(table.concat(rows[1].setups[1], ","), "5,0,100"); T.eq(table.concat(rows[2].setups[1], ","), "5,0,40"); T.eq(table.concat(rows[3].setups[1], ","), "100,20,120")
  T.eq(rows[4].value.text, "+0%", "the fourth row: the boss level bonus, +0% by default")
  T.eq(table.concat(rows[4].setups[1], ","), "0,0,100"); T.eq(rawget(rows[4].obj, "_p").OverrideSliderStepValue, 5)
  T.truthy(rows[4].tip:find("+0% to +100%", 1, true) and rows[4].tip:find("default: +0%", 1, true), "its tooltip names the range and the default")
  for _, i in ipairs({ 1, 2, 3, 4, 7 }) do
    T.eq(optionOf(rows[i]), M.OPTION_SLIDER, "a slider takes the option type of the game's slider row")
    T.eq(rawget(rows[i].obj, "_p").IsOverrideSliderStep, true)
    T.eq(#rows[i].onoffs, 0)
  end
  T.eq(rawget(rows[1].obj, "_p").OverrideSliderStepValue, 1); T.eq(rawget(rows[3].obj, "_p").OverrideSliderStepValue, 5)
  for _, i in ipairs({ 5, 6, 8 }) do
    T.eq(optionOf(rows[i]), M.OPTION_SWITCH, "a switch takes the option type of the game's On/Off row")
    T.eq(#rows[i].setups, 0); T.eq(rawget(rows[i].obj, "_p").IsOverrideSliderStep, nil)
  end
  T.eq(rows[5].onoffs[1], true, "config.lua: only beaten bosses"); T.eq(rows[6].onoffs[1], true, "config.lua: the message is on")
  T.eq(rows[8].onoffs[1], false, "config.lua: bossChoice is faction (regional), so Random boss reads Off")
  T.eq(rows[9].value.text, "100%", "the alphas' own chance: the tests' config has 100%"); T.eq(table.concat(rows[9].setups[1], ","), "100,0,100")
  T.eq(rows[10].value.text, "1", "one alpha per raid by default"); T.eq(table.concat(rows[10].setups[1], ","), "1,0,4")
  T.eq(rows[11].onoffs[1], true, "config.lua: up to that many")
  T.eq(rows[12].onoffs[1], true, "config.lua: alphas from any region")
  T.eq(rows[13].onoffs[1], true, "config.lua: the escort at your level")
  T.eq(rows[14].value.text, "0%", "the tests' config has no enhanced raid by chance (config.lua: 15%)"); T.eq(table.concat(rows[14].setups[1], ","), "0,0,100")
  T.eq(rawget(rows[14].obj, "_p").OverrideSliderStepValue, 5); T.eq(optionOf(rows[14]), M.OPTION_SLIDER)
  T.eq(rows[15].value.text, "100%", "the tests' config: the game's count (config.lua: 200%)"); T.eq(table.concat(rows[15].setups[1], ","), "100,100,400")
  T.eq(rawget(rows[15].obj, "_p").OverrideSliderStepValue, 25); T.eq(optionOf(rows[15]), M.OPTION_SLIDER)
  T.truthy(rows[15].tip:find("100-400%", 1, true) and rows[15].tip:find("default: 200%", 1, true), "its tooltip names the range and the default")
  T.eq(rows[16].onoffs[1], false, "config.lua: no growth with the base by default"); T.eq(optionOf(rows[16]), M.OPTION_SWITCH)
  T.eq(rows[17].onoffs[1], true, "config.lua: raiders fight back")
  T.eq(rows[18].value.text, "+0%", "no loot bonus by default"); T.eq(table.concat(rows[18].setups[1], ","), "0,0,200")
  T.eq(rows[8].title.text, "Reprisal: Random boss"); T.truthy(rows[8].tip:find("Off: the raid brings its own region", 1, true), "its tooltip says what Off does")
  T.falsy(s.edited(), "showing the draft is not an edit: the set-up calls' own events are not the player's")
  T.eq(#h.linesWith("World Settings: Reprisal's eighteen rows are in place (config.lua's values)"), 1)
  T.eq(fileText(iniPath(h)), nil, "nothing is written by looking")
  T.eq(#s.own[1].setups, 0, "the game's own rows are never set up by the mod")
end)

T.test("M2 placed under Enable Raid Events: the game's rows below keep their order and their slots; moved once per screen", function()
  local h, s = page({ screen = { caution = true } })
  local before = {}
  for i = 3, 4 do local r = s.own[i]; before[i] = { r.padding.Left, r.padding.Top, r.padding.Right, r.padding.Bottom, r.horizontal, r.vertical } end
  s.open(WORLD_ID, false)
  T.eq(order(s), "g1 g2 R C m1 m2 m3 m4 m5 m6 m7 m8 m9 m10 m11 m12 m13 m14 m15 m16 m17 m18 g3 g4", "the caution text stays with its setting")
  for i = 3, 4 do
    local r = s.own[i]
    T.eq(table.concat({ r.padding.Left, r.padding.Top, r.padding.Right, r.padding.Bottom, r.horizontal, r.vertical }, ","),
      table.concat(before[i], ","), "the game's row " .. i .. " keeps its slot")
  end
  for _, r in ipairs(s.rows()) do T.eq(r.padding.Left, 8); T.eq(r.padding.Top, 4) end
  local moves = s.moves
  s.open(WORLD_ID, false)
  T.eq(s.moves, moves, "the screen set up again finds the rows in place and moves nothing")
  T.eq(order(s), "g1 g2 R C m1 m2 m3 m4 m5 m6 m7 m8 m9 m10 m11 m12 m13 m14 m15 m16 m17 m18 g3 g4")
  T.eq(#h.linesWith("Reprisal's rows stay at its end"), 0); T.eq(#h.linesWith("could not be moved"), 0)
end)

T.test("M2 a moved game row keeps its lit or greyed look (Random Pal Mode of a new world), also when it is built again", function()
  local h, s = page({ screen = { greyed = { [4] = true } } })
  s.open(WORLD_ID, true)
  T.eq(order(s), "g1 g2 R m1 m2 m3 m4 m5 m6 m7 m8 m9 m10 m11 m12 m13 m14 m15 m16 m17 m18 g3 g4")
  T.eq(s.own[3].look, true, "a lit row below the anchor is lit again after the move")
  T.eq(s.own[4].look, false, "a greyed row stays greyed")
  T.eq(rawget(s.own[3].obj, "_p").NowEnabled, true); T.eq(rawget(s.own[4].obj, "_p").NowEnabled, false)
  T.eq(s.own[1].look, true, "a row above the anchor is not touched")
  s.own[3].look = false                                   -- the game builds the row again and loses its look once more
  h.fire(M.CONSTRUCT_PATH, s.own[3].obj); M.runOnce(0)
  T.eq(s.own[3].look, true, "replayed from a timer when the moved row is built again")
  s.own[1].look = false
  h.fire(M.CONSTRUCT_PATH, s.own[1].obj); M.runOnce(0)
  T.eq(s.own[1].look, false, "a row that was never moved is left to the game")
end)

T.test("M2 a moved selector gets its bars back and a moved button keeps its text (Random Pal Mode and its Seed, 2026-12-05)", function()
  local _, s = page({ screen = { selector = { [3] = { { "No Randomization", "By Region", "Completely Random" }, 0 } }, button = { [4] = "" } } })
  s.open(WORLD_ID, true)
  T.eq(order(s), "g1 g2 R m1 m2 m3 m4 m5 m6 m7 m8 m9 m10 m11 m12 m13 m14 m15 m16 m17 m18 g3 g4")
  local lr = s.own[3].lr
  T.eq(lr.bars, 3, "the bars are built again from the same choices")
  T.eq(lr.current, 0, "at the same index"); T.eq(lr.choices[3], "Completely Random")
  T.eq(s.own[4].button, "", "an empty Seed stays empty, so the game makes a seed when Completely Random is picked")
  local _, s2 = page({ screen = { button = { [3] = "9FE022B84FC02DFF6531" } } })
  s2.open(WORLD_ID, false)
  T.eq(s2.own[3].button, "9FE022B84FC02DFF6531", "a seed the game showed is shown again")
end)

T.test("M2 every row below the anchor keeps its order; without Enable Raid Events the rows stay at the end, with one line", function()
  local _, s = page({ screen = { raidAt = 1 } })   -- Enable Raid Events under the first row: three of the game's rows below
  s.open(WORLD_ID, false)
  T.eq(order(s), "g1 R m1 m2 m3 m4 m5 m6 m7 m8 m9 m10 m11 m12 m13 m14 m15 m16 m17 m18 g2 g3 g4")
  local h2, s2 = page({ screen = { raidAt = false } })
  s2.open(WORLD_ID, false)
  T.eq(order(s2), "g1 g2 g3 g4 m1 m2 m3 m4 m5 m6 m7 m8 m9 m10 m11 m12 m13 m14 m15 m16 m17 m18")
  T.eq(#h2.linesWith("World Settings: Enable Raid Events is not in the list; Reprisal's rows stay at its end"), 1)
  T.eq(#h2.linesWith("World Settings: Reprisal's eighteen rows are in place (config.lua's values)"), 1, "the rows still work")
end)

T.test("M2 the echo of a set-up call is not the player's hand: each row is set up once and nothing counts as an edit", function()
  local h, s = page({ screen = { echo = 0.4 } })              -- the game's slider answers 5.4 when it is given 5
  s.open(WORLD_ID, false)
  local rows = s.rows()
  for _, i in ipairs({ 1, 2, 3, 4, 7 }) do T.eq(#rows[i].setups, 1, "slider " .. i .. " was set up once") end
  for i = 5, 6 do T.eq(#rows[i].onoffs, 1, "switch " .. i .. " was set up once") end
  T.falsy(s.edited())
  T.eq(rows[1].value.text, "5%")
  s.save(true); M.runOnce(0)
  T.eq(fileText(iniPath(h)), nil, "nothing to keep")
end)

T.test("M3 the player's hand: the draft follows, the value reads with its unit, a level snaps to its step, the game's own rows are not ours", function()
  local h, s = page()
  s.open(WORLD_ID, false)
  local rows = s.rows()
  s.move(2, 4.0)
  T.eq(rows[2].value.text, "4%"); T.truthy(s.edited(), "the game is told the settings were edited")
  s.move(2, 0.0)
  T.eq(rows[2].value.text, "Off", "no gain per raid reads Off")
  s.move(1, 0.0)
  T.eq(rows[1].value.text, "0%", "the first chance has no Off")
  local before = #rows[3].setups
  s.move(3, 57.4)
  T.eq(rows[3].value.text, "55"); T.eq(#rows[3].setups, before + 1, "the slider is put on the step")
  T.eq(table.concat(rows[3].setups[#rows[3].setups], ","), "55,20,120")
  s.move(3, 55.0)
  T.eq(#rows[3].setups, before + 1, "a value already on its step is left alone")
  s.move(3, 0 / 0)
  T.eq(rows[3].value.text, "55", "not a number: the draft stays")
  -- the game's slider writes its bare number after telling the row: the unit comes back
  rows[1].value.text = "12"
  T.eq(h.fire(M.DISPLAY_PATHS[1], rows[1].slider).n, 0)
  T.eq(rows[1].value.text, "0%")
  rows[2].title.text = "?"
  h.fire(M.CONSTRUCT_PATH, rows[2].obj)
  T.eq(rows[2].title.text, "Reprisal: Chance gained per raid", "a row built again by the game gets its title back")
  -- one of the game's own rows moves: nothing of ours
  local writes = #M.writes
  h.fire(M.SLIDER_EVENT, s.own[1].obj, 3.0); h.fire(M.SWITCH_EVENT, s.own[2].obj, true); h.fire(M.DISPLAY_PATHS[2], s.own[1].slider); h.fire(M.CONSTRUCT_PATH, s.own[3].obj)
  T.eq(#M.writes, writes, "nothing written for a row that is not ours")
  T.eq(s.own[1].title.text, nil); T.eq(#s.own[1].setups, 0)
  T.eq(fileText(iniPath(h)), nil, "a slider move keeps nothing")
end)

T.test("M4 kept only when the game says it saved, from a queued timer; the world then plays by its own values", function()
  local w = withWorld(gworld({ { towers = {} } }), WORLD_ID)             -- nobody has beaten the boss: config.lua's gate says no
  local h, s = page({ world = w })
  s.open(WORLD_ID, false)
  s.move(1, 100.0); s.move(5, false); s.move(3, 30.0)
  s.save(false); M.runOnce(0)
  T.eq(fileText(iniPath(h)), nil, "the game did not save: nothing kept")
  local opened = #M.opened
  T.eq(s.save(true).n, 0)
  for i = opened + 1, #M.opened do T.falsy(M.opened[i].path:find("world%-settings"), "the save frame opened " .. M.opened[i].path) end
  T.eq(fileText(iniPath(h)), nil, "nothing is written inside the hook frame")
  M.runOnce(0)
  T.contains(fileText(iniPath(h)), "[" .. WORLD_ID .. "]\nchanceStartPercent=100\nchanceStepPercent=5\nmaxBossLevel=30\nbossLevelBonus=0\nrequireBeaten=0\nannounce=1\n")
  T.eq(#h.linesWith("World Settings: Reprisal's values are kept for the selected world"), 1)
  T.contains(h.logText(), "boss chance after a boss raid 100%")
  s.save(true); M.runOnce(0)
  T.eq(#h.linesWith("values are kept"), 1, "nothing changed since: nothing written again")
  T.notContains(h.logText(), WORLD_ID)
  local inc = fullRaid(h, w)
  T.eq(h.members(inc)[1], "GYM_MoonQueen/30/no", "the world's own values: 100%, any boss, level 30 at most")
end)

T.test("M4 a cancelled edit keeps nothing: the screen set up again shows the kept values, and a save then writes nothing", function()
  local h, s = page()
  s.open(WORLD_ID, false)
  s.move(1, 60.0)
  s.open(WORLD_ID, false)                                     -- the player left without saving and came back
  T.eq(s.created, 18, "the same eighteen rows")
  T.eq(s.row(1).value.text, "5%", "the draft is gone")
  s.save(true); M.runOnce(0)
  T.eq(fileText(iniPath(h)), nil)
end)

T.test("M5 a new world: its values wait until the game names it, then are kept under that name", function()
  local now = OTHER_ID                                        -- the world selected before
  local w = world()
  w.add("PalGameInstance", M.newObject("PalGameInstance", { GetSelectedWorldSaveDirectoryName = function() return now end }))
  local h, s = page({ world = w })
  s.open("", true)                                            -- a world about to be made has no folder
  T.eq(#s.rows(), 18)
  T.eq(#h.linesWith("World Settings: Reprisal's eighteen rows are in place (a new world)"), 1)
  s.move(2, 10.0); s.move(6, true)
  T.eq(s.start().n, 0)
  M.runOnce()
  T.eq(fileText(iniPath(h)), nil, "still the old world's name: nothing kept yet")
  now = WORLD_ID
  M.runOnce()
  T.contains(fileText(iniPath(h)), "[" .. WORLD_ID .. "]\nchanceStartPercent=5\nchanceStepPercent=10\nmaxBossLevel=100\nbossLevelBonus=0\nrequireBeaten=1\nannounce=1\n")
  T.notContains(fileText(iniPath(h)), OTHER_ID)
  T.eq(#h.linesWith("World Settings: Reprisal's values are kept for the new world"), 1)
  T.eq(M.runOnce(), 0, "no timer is left running")
end)

T.test("M5 a new world left as it is keeps nothing; one that never starts is given up with one line", function()
  local now = OTHER_ID
  local w = world()
  w.add("PalGameInstance", M.newObject("PalGameInstance", { GetSelectedWorldSaveDirectoryName = function() return now end }))
  local h, s = page({ world = w })
  s.open("", true)
  s.start()
  T.eq(M.runOnce(), 0, "nothing was changed: nothing waits")
  now = WORLD_ID
  T.eq(fileText(iniPath(h)), nil)
  now = OTHER_ID
  s.open("", true)
  s.move(1, 50.0)
  s.start()
  for i = 1, 60 do M.runOnce() end
  T.eq(#h.linesWith("World Settings: the new world was not seen to start, Reprisal's values were NOT kept for it"), 1)
  T.eq(M.runOnce(), 0, "the wait ended")
  T.eq(fileText(iniPath(h)), nil)
end)

T.test("M6 the screen shown for another world reuses its rows and shows that world's own values; an unknown world keeps nothing", function()
  local ini = iniOf(OTHER_ID, { "chanceStartPercent=40", "chanceStepPercent=0", "maxBossLevel=60", "requireBeaten=0", "announce=1" })
  local h, s = page({ prepare = writeIni(ini) })
  s.open(WORLD_ID, false)
  s.move(1, 70.0)
  s.open(OTHER_ID, false)
  T.eq(s.created, 18, "no second set of rows"); T.eq(#s.children, 23)
  T.eq(order(s), "g1 g2 R m1 m2 m3 m4 m5 m6 m7 m8 m9 m10 m11 m12 m13 m14 m15 m16 m17 m18 g3 g4", "the rows stay under Enable Raid Events")
  local rows = s.rows()
  T.eq(rows[1].value.text, "40%"); T.eq(rows[2].value.text, "Off"); T.eq(rows[3].value.text, "60")
  T.eq(rows[5].onoffs[#rows[5].onoffs], false); T.eq(rows[6].onoffs[#rows[6].onoffs], true)
  T.eq(#h.linesWith("World Settings: Reprisal's eighteen rows are in place (this world's own values)"), 1)
  s.save(true); M.runOnce(0)
  T.eq(fileText(iniPath(h)), ini, "the first world's unsaved edit went nowhere, the file is as it was")
  s.open("not a world folder", false)
  T.eq(#h.linesWith("World Settings: the selected world could not be identified, Reprisal's rows are not shown"), 1)
  s.move(1, 90.0)
  s.save(true); M.runOnce(0)
  T.eq(fileText(iniPath(h)), ini, "a world that is not known keeps nothing")
end)

T.test("M7 the game's own rows can come a few frames late: the rows are added then; never there, one line and no more tries", function()
  local h, s = page({ screen = { notReady = true } })
  s.open(WORLD_ID, false)
  T.eq(#s.rows(), 0); T.eq(#h.linesWith("World Settings"), 0, "waiting, not failing")
  M.runOnce(); M.runOnce()
  T.eq(#s.rows(), 0)
  s.ready()
  M.runOnce()
  T.eq(#s.rows(), 18)
  T.eq(#h.linesWith("World Settings: Reprisal's eighteen rows are in place"), 1)
  local h2, s2 = page({ screen = { notReady = true } })
  s2.open(WORLD_ID, false)
  for i = 1, 30 do M.runOnce() end
  T.eq(#h2.linesWith("World Settings: Reprisal's rows could not be added: the game's own rows are not there yet"), 1)
  T.eq(M.runOnce(), 0, "no retry is left")
  T.eq(s2.created, 0)
end)

T.test("M8 a screen function the game says is native is never hooked, and the log says which", function()
  local w = withWorld(world(), WORLD_ID)
  local h = M.boot({ world = w })
  local regs = #M.hookRegs
  local s = M.settingsScreen(w, h, { native = { [M.SAVED_PATH] = true } })
  s.load()
  T.eq(#M.hookRegs - regs, 8)
  T.eq(w.hooks[M.SAVED_PATH], nil)
  T.eq(#h.linesWith("World Settings: a hook is NOT registered (a native function cannot be ruled out): OnCompletedSaveSetting"), 1)
  for _, fn in ipairs(M.notifies) do fn(s.outer) end
  T.eq(#h.linesWith("a hook is NOT registered"), 1, "said once")
end)

T.test("M9 a server never builds the screen: no hook of it, no line about it, and the raids run as before", function()
  local w = withWorld(world(), WORLD_ID)
  local h = M.boot({ world = w, config = cfgSource(NOGATE) })
  local inc = fullRaid(h, w)
  T.truthy(isBoss(h, inc))
  T.eq(#M.hookRegs, 4)
  T.eq(#h.linesWith("World Settings"), 0)
  T.eq(#M.forbidden, 0)
  T.eq(fileText(iniPath(h)), nil)
end)

T.test("M9 a callback of the screen that fails is said in the log and never reaches the game", function()
  local h, s = page()
  s.open(WORLD_ID, false)
  rawget(s.row(1).obj, "_p").Text_OptionTitle = nil            -- the row lost its title widget
  T.eq(h.fire(M.CONSTRUCT_PATH, s.row(1).obj).n, 0, "the callback returned normally")
  T.eq(#h.linesWith("World Settings: a callback failed:"), 1)
end)

T.test("M4 the Random boss row: a switch like the others, kept in the file and shown again", function()
  local h, s = page()
  s.open(WORLD_ID, false)
  T.eq(s.row(8).onoffs[1], false, "config.lua is regional: Off")
  s.move(8, true)
  T.truthy(s.edited(), "a move of the eighth row is an edit")
  s.save(true); M.runOnce(0)
  T.contains(fileText(iniPath(h)), "announce=1\nbossCancelPercent=300\nrandomBoss=1\n")
  s.open(WORLD_ID, false)
  T.eq(s.row(8).onoffs[#s.row(8).onoffs], true, "shown again as On")
  T.eq(#s.rows(), 18)
end)

T.finish("test_flow_page")
