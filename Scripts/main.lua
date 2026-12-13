-- Reprisal (the version is R.VERSION, src/rules.lua; the "loaded" line says it): boss raids (tower bosses and alphas), server side only. Entry point: load the files, wire them, start the timers.
-- Nothing touches the game here: the hooks are registered from the first game-thread tick (src/hooks.lua), never
-- from this load thread. Timers: ExecuteInGameThreadWithDelay and LoopInGameThreadWithDelay only, integer delays.
local source = debug.getinfo(1, "S").source:gsub("^@", "")
local root = source:match("^(.*[/\\])Scripts[/\\]main%.lua$")
if not root then
  pcall(print, "[Reprisal] cannot resolve the mod folder from " .. tostring(source) .. ", the mod is idle\n")
  return
end

local logPath = root .. "reprisal.log"
local logMaxBytes = 512 * 1024   -- replaced by config.logMaxKB once the config is read
local logBytes                    -- size of reprisal.log, known after the first line is written
local clock = function() return os.date("%Y-%m-%d %H:%M:%S") end
local text

local function fileSize()
  local f = io.open(logPath, "rb")
  if not f then return 0 end
  local n = f:seek("end")
  f:close()
  return n or 0
end

-- The log never goes silent and never grows without bound: past the cap the file becomes reprisal.log.1 (the
-- one before it is removed) and a new reprisal.log starts. The cap also applies to a log left by an earlier run.
local function appendLine(line)
  pcall(function()
    if logBytes == nil then logBytes = fileSize() end
    local note
    if logBytes > 0 and logBytes + #line + 1 > logMaxBytes then
      os.remove(logPath .. ".1")
      os.rename(logPath, logPath .. ".1")
      logBytes = 0
      note = clock() .. " log rotated: the earlier lines are in reprisal.log.1"
    end
    local f = io.open(logPath, "a")
    if f then
      if note then f:write(note .. "\n"); logBytes = logBytes + #note + 1 end
      f:write(line .. "\n")
      f:close()
      logBytes = logBytes + #line + 1
    end
  end)
end

-- One log line: open, append, close, so a crash loses nothing; and print with the prefix.
local function log(msg)
  local line = text and text.logLine(clock(), msg) or (clock() .. " " .. tostring(msg))
  appendLine(line)
  pcall(print, "[Reprisal] " .. tostring(msg) .. "\n")
end

-- The "loaded" line is the mod's verdict on its own start, written when the start is over, so that a reader (the production
-- driver) can trust it: "Reprisal v<version> loaded" when every file is in and the wiring ran, and "... loaded WITH ERRORS:
-- <what>" when the mod is idle or a part of it failed. It is never the first sign of life: a failure line comes before it.
local rules
local function loadedLine(problem)
  local head = "Reprisal" .. ((rules and rules.VERSION) and (" v" .. rules.VERSION) or "") .. " loaded"
  log(problem and (head .. " WITH ERRORS: " .. problem) or head)
end

local function load(name)
  local ok, res = pcall(dofile, root .. "src/" .. name .. ".lua")
  if not ok then
    log("could not load src/" .. name .. ".lua: " .. tostring(res) .. " (the mod is idle)")
    return nil
  end
  return res
end

text = load("text")
rules = load("rules")
if not (text and rules) then loadedLine("src/text.lua or src/rules.lua could not be loaded (the mod is idle)"); return end

local okc, raw = pcall(dofile, root .. "config.lua")
if not okc then
  log("config.lua could not be loaded: " .. tostring(raw) .. " (the mod is idle)")
  loadedLine("config.lua could not be loaded (the mod is idle)")
  return
end
local cfg, notes = rules.checkConfig(raw)
local lootProblem
local okl, lootRaw = pcall(dofile, root .. "loot.lua")
if not okl then
  log("loot.lua could not be loaded: " .. tostring(lootRaw) .. " (a boss death grants nothing)")
  lootRaw = nil
  lootProblem = "loot.lua could not be loaded (a boss death grants nothing)"
end
-- the alpha Pals of the map (alphas.lua), read only when config.alphas is on: a mistake there leaves a raid of Pals only counted
local alphaRaw, alphaProblem
if cfg.alphas then
  local oka, res = pcall(dofile, root .. "alphas.lua")
  if oka then
    alphaRaw = res
  else
    log("alphas.lua could not be loaded: " .. tostring(res) .. " (a raid of Pals is only counted)")
    alphaProblem = "alphas.lua could not be loaded (a raid of Pals is only counted)"
  end
end
logMaxBytes = cfg.logMaxKB * 1024
for _, n in ipairs(notes) do log(n) end

if type(ExecuteInGameThreadWithDelay) ~= "function" or type(LoopInGameThreadWithDelay) ~= "function" then
  log("the loader has no game-thread timers (tested loader: 2281fa31), the mod is idle")
  loadedLine("the loader has no game-thread timers (the mod is idle)")
  return
end
pcall(math.randomseed, os.time())

local X = {
  root = root, scripts = root .. "Scripts/", rules = rules, text = text, cfg = cfg, log = log,
  now = os.time, rng = function() return math.random() end,
  stats = { waves = 0, inits = 0, bosses = 0, loots = 0, visits = 0, dupFires = 0 },
  lootRaw = lootRaw, alphaRaw = alphaRaw,
  prep = { bosses = {}, alphas = {}, lootPlan = nil, alphaLootPlan = nil, wavesReady = false, bossesChecked = false, alphasChecked = false, lootChecked = false },
}

local mGame, mBoss, mHooks, mState, mWorld = load("game"), load("boss"), load("hooks"), load("state"), load("world")
local mMenu = load("menu")
local mFight = load("fight")
local mNego = load("negotiator")
local mDev = cfg.dev and load("dev") or nil
if not (mGame and mBoss and mHooks and mState and mWorld and mMenu and mFight and mNego) or (cfg.dev and not mDev) then
  loadedLine("a src file could not be loaded (the mod is idle)")
  return
end

local okInit, errInit = pcall(function()
  mGame(X)
  mState(X)
  mWorld(X)
  mBoss(X)
  mNego(X)
  mFight(X)
  mHooks(X)
  mMenu(X)
  if mDev then mDev(X) end
end)
if not okInit then
  log("start-up error: " .. tostring(errInit) .. " (the mod is idle)")
  loadedLine("start-up error (the mod is idle)")
  return
end
loadedLine((lootProblem and alphaProblem) and (lootProblem .. "; " .. alphaProblem) or lootProblem or alphaProblem)

local mins = {}
for id, lv in pairs(cfg.minBossLevel) do mins[#mins + 1] = id .. "=" .. lv end
table.sort(mins)
log(string.format("config: chanceStart=%s chanceStep=%s minLevel=%d maxLevel=%d (0 = the game's cap) minBossLevel=%s playerRadiusCm=%s raiseGoons=%s requireBeaten=%s gateUnreadable=%s bossChoice=%s lootTo=%s announce=%s bodySeconds=%d bossCancelPercent=%d palShare=%d negotiator=%s fightBack=%s levelBonus=%d lootBonus=%d enhancedChance=%s raidSizeMax=%d raidGrowth=%s alphas=%s alphaExclude=%s dev=%s",
  text.fmt(cfg.chanceStart), text.fmt(cfg.chanceStep), cfg.minLevel, cfg.maxLevel, #mins > 0 and table.concat(mins, ",") or "none",
  text.fmt(cfg.playerRadiusCm), tostring(cfg.raiseGoons),
  tostring(cfg.requireBeaten), cfg.gateUnreadable, cfg.bossChoice, cfg.lootTo, tostring(cfg.announce), cfg.bodySeconds, cfg.bossCancelPercent, cfg.palShare, cfg.negotiator, tostring(cfg.fightBack), cfg.levelBonus, cfg.lootBonus, text.fmt(cfg.enhancedChance), cfg.raidSizeMax, tostring(cfg.raidGrowth),
  tostring(cfg.alphas), #cfg.alphaExclude > 0 and table.concat(cfg.alphaExclude, ",") or "none", tostring(cfg.dev)))
X.chance.load()   -- the rising chance's file, read once

-- Timers are the last statements. The hooks are registered on the first timer tick, on the game thread.
X.hooks.begin()
X.game.later(1000, function() X.menu.begin() end)   -- the World Settings rows, watched for from the game thread
if cfg.dev then X.dev.start() end
