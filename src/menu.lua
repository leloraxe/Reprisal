-- Reprisal: its seventeen rows in the game's World Settings screen (the title menu, for a world the player hosts).
-- Loaded as `return function(X) ... end`. This is the one file that touches the game's menus, and the only one that uses
-- NotifyOnNewObject: the screen's classes are loaded when the player opens it, so the hooks are registered then, each behind
-- a StaticFindObject and a native-flag check, like the raid hooks. A dedicated server never builds this screen: there the
-- notification never fires and nothing else in this file runs.
-- The rows are the game's own row widget, set up the way the game sets up its own rows: SetupIntValue for a slider,
-- SetupOnOff for a switch, with the option type copied from one of the game's rows of the same kind (functions and option
-- types read in the 1.0.5 game files: .local/settings-page-20261203/widget-functions-1.0.5.txt). The way of adding a row is
-- the one Growing Grounds uses in the same screen.
-- What the screen shows is a DRAFT. It is kept in world-settings.ini (src/world.lua) only when the game says it saved the
-- world's settings, from a queued timer; a slider move, a cancel or a closed screen keeps nothing.
return function(X)
  local R, G = X.rules, X.game
  local Mn = {}

  local UI = "/Game/Pal/Blueprint/UI/"
  local MENU = UI .. "UserInterface/Title/WBP_Title_WorldSettings.WBP_Title_WorldSettings_C"
  local ROW = UI .. "UserInterface/Title/WBP_Title_WorldSettings_ListContent.WBP_Title_WorldSettings_ListContent_C"
  local OUTER = UI .. "Title/WBP_WorldSetting.WBP_WorldSetting_C"
  local SLIDER = UI .. "UserInterface/MainMenu/Option/WBP_OptionSettings_ListContentSlider.WBP_OptionSettings_ListContentSlider_C"
  local WATCHED = "/Script/Pal.PalUIWorldSettingBase"
  local LIBRARY = "/Script/UMG.Default__WidgetBlueprintLibrary"
  local MARK = "assets/reprisal-mark.png"
  local FUNC_NATIVE = 0x400
  local ATTACH_TRIES, ATTACH_MS = 20, 100       -- the game's own rows can be missing on the screen's first frames
  local NEW_TRIES, NEW_MS = 60, 2000            -- a new world gets its save folder a little after "start"

  Mn.PATHS = {
    setup = MENU .. ":Setup",
    slider = ROW .. ":BndEvt__WBP_Title_WorldSettings_ListContent_WBP_OptionSettings_ListContentSlider_K2Node_ComponentBoundEvent_8_OnValueChanged__DelegateSignature",
    switch = ROW .. ":BndEvt__WBP_Title_WorldSettings_ListContent_WBP_OptionSettings_ListContentSwitch_K2Node_ComponentBoundEvent_3_OnSwitcherChanged__DelegateSignature",
    construct = ROW .. ":Construct",
    saved = OUTER .. ":OnCompletedSaveSetting",
    newGame = OUTER .. ":StartNewGame",
    display = {
      SLIDER .. ":AddConstantValue", SLIDER .. ":AddPercent",
      SLIDER .. ":BndEvt__WBP_OptionSettings_ListContentSlider_Slider_K2Node_ComponentBoundEvent_0_OnFloatValueChangedEvent__DelegateSignature",
    },
  }
  Mn.WATCHED = WATCHED

  -- The title and the tooltip of each row, by setting key.
  Mn.TEXTS = {
    chanceStartPercent = { "Reprisal: Boss chance after a boss raid",
      "Chance that the next raid brings a boss right after a boss raid, and before the first one: 0-100%; default: 0%. Each raid then adds the chance gained per raid." },
    chanceStepPercent = { "Reprisal: Chance gained per raid",
      "Chance added by every raid on your bases that brings no boss, raids of Pals included: 0-40%; default: 10%. A boss puts the chance back to its start. Off: the chance never rises." },
    maxBossLevel = { "Reprisal: Highest boss level",
      "The highest level a raid boss can have: 20-120; default: 100. The boss level follows the players and the strongest Pals of the raided base." },
    bossLevelBonus = { "Reprisal: Boss level bonus",
      "Makes tower bosses stronger: their usual level plus this much, +0% to +100%; default: +0%. A boss of level 50 comes at 60 with +20%. The highest boss level above still caps it. Alphas and escorts come at your level." },
    requireBeaten = { "Reprisal: Only bosses you have beaten",
      "On: a boss joins a raid only when a guild member who is online has beaten its tower. Off: the boss of the raiding faction can come whoever has beaten it." },
    announce = { "Reprisal: Boss raid message",
      "On: one system message names the boss when its wave starts." },
    bossCancelPercent = { "Reprisal: Boss raid cancel price",
      "What the negotiator asks to cancel a boss raid, as a percent of the game's own price: 100-1000%; default: 300%. 100% is the game's price." },
    alphaChancePercent = { "Reprisal: Alpha chance per raid of Pals",
      "Chance that a raid of Pals brings alphas: 0-100%; default: 20%. It is fixed: it does not rise from raid to raid, and alphas leave the boss chance as it is. How many alphas come follows the raid's size: 1 to 4. 0%: no alphas. alphas = false in config.lua turns alphas off for every world, whatever this row says." },
    alphasAnyRegion = { "Reprisal: Alphas from any region",
      "On: a raid of Pals can bring any alpha of the map that your guild has beaten. Off: only alphas of the raided base's region." },
    raiseEscort = { "Reprisal: Escort at your level",
      "On: the raiders who come with a boss or alphas are raised to your level: the average of the guild's players in the base and their strongest Pals. Off: they keep the game's level. A raider is never lowered." },
    enhancedChancePercent = { "Reprisal: Enhanced raid chance",
      "Chance that a raid is enhanced, with more raiders in every wave: 0-100%; default: 50%. It is fixed, rolled once per raid. A boss raid, tower boss or alphas, is always enhanced, unless the row Enhanced boss raids is Off. 0%: only boss raids, and none while Enhanced boss raids is Off." },
    raidSizeMaxPercent = { "Reprisal: Enhanced raid size, up to",
      "How much bigger an enhanced raid is: each one rolls once, between +50% and this, +50% to +300%; default: +100%. +100% doubles the game's raiders in every wave. At most 40 raiders in a wave. The boss, the alphas and the escort come on top of the larger wave. A raid of Pals brings more alphas the bigger it is." },
    raidGrowth = { "Reprisal: Enhanced raid grows with your base",
      "On: the waves of an enhanced raid also grow with the raid's level, which the game draws from your base: x1 at level 20 or below, x1.5 at level 35, x2 at level 50, up to x3 at level 80 or more, on top of the size above. Off: the size above only. Never more than 40 raiders." },
    enhancedBoss = { "Reprisal: Enhanced boss raids",
      "On: a boss raid, with a tower boss or alphas, is always enhanced, whatever the chance above says. Off: a boss raid rolls the enhanced raid chance once like any other raid, and a raid of Pals that is not enhanced brings one alpha." },
    fightBack = { "Reprisal: Raiders fight back",
      "On: the first hit on a raider marching to your base makes its whole wave stop and fight. Off: the game's own raiders, who only fight once they arrive." },
    lootBonusPercent = { "Reprisal: Loot bonus",
      "More of everything Reprisal gives when a boss or an alpha dies: +0% to +200%; default: +0%. The amounts grow; the chances of each item stay the same." },
    randomBoss = { "Reprisal: Random boss",
      "On: a boss raid can bring any boss your guild is allowed to meet (see the row above), whatever its region, and the whole raid turns to that boss's clan. Off: the raid brings its own region's boss." },
  }

  local screens = {}    -- screen name -> its state (the world, the draft, its rows by setting key)
  local owned = {}      -- row name -> { screen, row, field, slider }: the rows this file made, and only those
  local moved = {}      -- row name -> true: the game's rows place() took off and put back (their lit/greyed look is replayed)
  local sliders = {}    -- name of a row's slider widget -> row name
  local hooked = {}     -- hook path -> true once registered (or refused for good)
  local markTexture
  local pendingNew

  local function fullName(o)
    local ok, s = pcall(function() return o:GetFullName() end)
    if ok and type(s) == "string" then return s end
    return nil
  end

  local function guard(what, fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok then X.log("World Settings: " .. what .. " failed: " .. tostring(err)) end
    return ok
  end

  local function childNamed(panel, name)
    if not name then return nil end
    for i = 0, panel:GetChildrenCount() - 1 do
      local child = panel:GetChildAt(i)
      if G.valid(child) and fullName(child) == name then return child end
    end
    return nil
  end

  local function forget(rowName)
    local e = rowName and owned[rowName]
    if not e then return end
    if e.slider then sliders[e.slider] = nil end
    owned[rowName] = nil
  end

  local function drop(screenName)
    local state = screens[screenName]
    if not state then return end
    for _, rowName in pairs(state.rows) do forget(rowName) end
    screens[screenName] = nil
  end

  local function paint(row, f, v)
    local t = Mn.TEXTS[f.key]
    row.Text_OptionTitle:SetText(FText(t[1]))
    row:SetToolTipText(FText(t[2]))
    if f.kind == "slider" then
      row.WBP_OptionSettings_ListContentSlider.BP_PalTextBlock_Value:SetText(FText(R.worldShow(f, v)))
    end
  end

  -- The small red mark before a row's title, when the picture is in the mod folder (a server copy carries none).
  local function mark(row)
    local f = io.open(X.root .. MARK, "rb")
    if not f then return end
    f:close()
    local renderer, imageClass = G.find("/Script/Engine.Default__KismetRenderingLibrary"), G.find("/Script/UMG.Image")
    if not renderer or not imageClass then return end
    if not G.valid(markTexture) then markTexture = renderer:ImportFileAsTexture2D(row, X.root .. MARK) end   -- checked again at each use
    if not G.valid(markTexture) then return end
    local title = row.Text_OptionTitle
    local column = title:GetParent()
    local canvas = column:GetParent()
    if not G.valid(canvas) or not canvas:IsA("/Script/UMG.CanvasPanel") then return end
    local size = title.Font.Size
    if type(size) ~= "number" or size <= 0 then return end
    local image = StaticConstructObject(imageClass, row.WidgetTree, FName("Reprisal_SettingsMark"))
    if not G.valid(image) then return end
    image:SetBrushFromTexture(markTexture, false)
    image:SetVisibility(4)   -- SelfHitTestInvisible: the row keeps the mouse and the keyboard
    local position = column.Slot:GetPosition()
    local slot = canvas:AddChildToCanvas(image)
    slot:SetAnchors({ Minimum = { X = 0, Y = 0.5 }, Maximum = { X = 0, Y = 0.5 } })
    slot:SetAlignment({ X = 0, Y = 0.5 })
    slot:SetPosition({ X = position.X, Y = 0 })
    slot:SetSize({ X = size, Y = size })
    column.Slot:SetPosition({ X = position.X + size * 1.3, Y = position.Y })
  end

  -- One of the seventeen rows at the end of the list, spaced like the game's rows.
  local function addOwn(panel, row)
    panel:AddChild(row):SetPadding({ Left = 8, Top = 4, Right = 5, Bottom = 0 })
  end

  -- A game row is lit or greyed by AnmEvent_SetEnableBuutton(on), which plays an animation and keeps the answer in NowEnabled,
  -- and does nothing when asked for what NowEnabled already says. Taking a row off the list loses the animation's result but
  -- not NowEnabled: "Random Pal Mode" of a new world then stays greyed and empty (seen 2026-12-05, Reprisal on, Growing
  -- Grounds off). Asking for the opposite first makes the row play its animation again, to the state it already claims.
  -- The choices of a left/right selector, read as Lua strings (its Selections stay when its bars are cleared).
  local function choices(lr)
    local out = {}
    local arr = lr.Selections
    local n = arr:GetArrayNum()
    for i = 1, n do out[i] = arr[i]:ToString() end
    return out
  end

  -- The text of a row's button (the Seed of "Random Pal Mode"), or nil when the row has none. A row put back on the list runs
  -- its own start-up again, which writes the button's default text ("None") over what the game set: the game then sees a
  -- seed that is not empty and makes none when "Completely Random" is picked (seen 2026-12-05). place() keeps it and puts it back.
  local function buttonText(row)
    local b = row.WBP_Title_WorldSettings_ListButton
    if not G.valid(b) then return nil end
    local t = b.Text_Main
    if not G.valid(t) then return nil end
    return t:GetText():ToString()
  end

  -- A moved game row loses three things the game set on it before the move (the third, its button text, is kept by place()):
  -- * its lit or greyed look. AnmEvent_SetEnableBuutton(on) plays an animation and keeps the answer in NowEnabled, and does
  --   nothing when asked for what NowEnabled already says: asking for the opposite first makes it play again.
  -- * the bars of its left/right selector: the selector's Destruct clears them (LRBars) but keeps its choices (Selections),
  --   and its arrows walk the bars, so "Random Pal Mode" of a new world showed no text and could not be set (2026-12-05).
  --   SetupSelections, the selector's own set-up, builds the bars again from the same choices and the same index.
  local function replay(row)
    if not moved[fullName(row) or ""] then return end
    local on = row.NowEnabled
    if type(on) == "boolean" then
      row.NowEnabled = not on
      row:AnmEvent_SetEnableBuutton(on)
    end
    local lr = row.WBP_OptionSettings_ListContentLR
    if G.valid(lr) then
      local list = choices(lr)
      if #list > 0 then lr:SetupSelections(list, lr.Current) end
    end
  end

  -- Put the seventeen rows right under the game's "Enable Raid Events" (PK, 2026-12-05: "right under them"). The list takes a
  -- row only at its end, so the rows that follow the anchor are taken off and put back after the seventeen, each with its own
  -- slot settings, all read before anything moves: the game's rows (and another mod's) keep their order and their look.
  -- Growing Grounds moves its rows the same way under its own anchor; the two moves keep each other's order whichever runs
  -- first. Returns false when the anchor is not a row of the list: the seventeen rows then stay at its end.
  local function place(panel, anchor, group)
    local anchorName = fullName(anchor)
    local count = panel:GetChildrenCount()
    local at
    for i = 0, count - 1 do
      if fullName(panel:GetChildAt(i)) == anchorName then at = i; break end
    end
    if not at then return false end
    -- the game's caution text stays with its own setting
    while at + 1 < count and (fullName(panel:GetChildAt(at + 1)) or ""):find("Overlay_Caution_", 1, true) do at = at + 1 end
    local mine, already = {}, true
    for i, row in ipairs(group) do
      mine[fullName(row)] = true
      if at + i >= count or fullName(panel:GetChildAt(at + i)) ~= fullName(row) then already = false end
    end
    if already then return true end
    local tail = {}
    for i = at + 1, count - 1 do
      local child = panel:GetChildAt(i)
      if not mine[fullName(child)] then
        local slot = child.Slot
        local pad = slot.Padding
        tail[#tail + 1] = { child = child, padding = { Left = pad.Left, Top = pad.Top, Right = pad.Right, Bottom = pad.Bottom },
          horizontal = slot.HorizontalAlignment, vertical = slot.VerticalAlignment }
        local ok, text = pcall(buttonText, child)
        if ok then tail[#tail].button = text end
      end
    end
    for _, row in ipairs(group) do row:RemoveFromParent() end
    for _, e in ipairs(tail) do e.child:RemoveFromParent() end
    for _, row in ipairs(group) do addOwn(panel, row) end
    for _, e in ipairs(tail) do
      local slot = panel:AddChild(e.child)
      slot:SetPadding(e.padding); slot:SetHorizontalAlignment(e.horizontal); slot:SetVerticalAlignment(e.vertical)
    end
    for _, e in ipairs(tail) do
      if e.button ~= nil then
        local ok, err = pcall(function() e.child.WBP_Title_WorldSettings_ListButton.Text_Main:SetText(FText(e.button)) end)
        if not ok then X.log("World Settings: a moved row's button text could not be put back: " .. tostring(err)) end
      end
      local name = fullName(e.child)
      if name then
        moved[name] = true
        local ok, err = pcall(replay, e.child)
        if not ok then X.log("World Settings: a moved row could not be set again: " .. tostring(err)) end
      end
    end
    return true
  end

  -- Make the seventeen rows (or find them again), put them under "Enable Raid Events", and show the draft in them.
  -- Returns true, or false and what is missing. The game's own rows are moved only by place(), never changed.
  local function attach(state)
    state.ready = false
    local menu = state.menu
    if not G.valid(menu) or fullName(menu) ~= state.name then return false, "the screen is gone" end
    local panel = G.readObj(menu, "ScrollBox_DifficultySetting")
    local sliderLike, switchLike = G.readObj(menu, "WorldSettings_BaseCampWorkerNum"), G.readObj(menu, "WorldSettings_EnableRaid")
    local class, library = G.find(ROW), G.find(LIBRARY)
    if not (panel and sliderLike and switchLike and class and library) then return false, "the game's own rows are not there yet" end
    -- state.ready stays false until the end: the set-up calls below fire the rows' change events, and those are not the player's
    local group = {}
    for _, f in ipairs(R.WORLD_FIELDS) do
      local row = childNamed(panel, state.rows[f.key])
      if not row then
        forget(state.rows[f.key])
        row = library:Create(menu, class, menu:GetOwningPlayer())
        if not G.valid(row) then return false, "a row could not be created" end
        if f.kind == "slider" then
          row.OptionType = sliderLike.OptionType
          row.IsOverrideSliderStep, row.OverrideSliderStepValue = true, f.step
        else
          row.OptionType = switchLike.OptionType
        end
        local name = fullName(row)
        local slider = f.kind == "slider" and fullName(row.WBP_OptionSettings_ListContentSlider) or nil
        state.rows[f.key] = name
        owned[name] = { screen = state.name, row = row, field = f, slider = slider }
        if slider then sliders[slider] = name end
        addOwn(panel, row)
        pcall(mark, row)   -- the mark is an ornament: a row without it is a good row
      end
      local v = state.draft[f.key]
      if f.kind == "slider" then row:SetupIntValue(v, f.min, f.max) else row:SetupOnOff(v) end
      paint(row, f, v)
      group[#group + 1] = row
    end
    if not state.placed then
      local ok, under = pcall(place, panel, switchLike, group)
      state.placed = true   -- tried once per screen: a failed move is not tried again on the same list
      if not ok then X.log("World Settings: Reprisal's rows could not be moved under Enable Raid Events: " .. tostring(under))
      elseif not under then X.log("World Settings: Enable Raid Events is not in the list; Reprisal's rows stay at its end") end
    end
    state.ready = true
    return true
  end

  local function tryAttach(state)
    if screens[state.name] ~= state then return end
    local ok, done, why = pcall(attach, state)
    if ok and done then
      X.log("World Settings: Reprisal's seventeen rows are in place (" .. (state.isNew and "a new world" or (state.own and "this world's own values" or "config.lua's values")) .. ")")
      return
    end
    state.tries = state.tries + 1
    if state.tries >= ATTACH_TRIES then
      X.log("World Settings: Reprisal's rows could not be added: " .. tostring(ok and why or done))
      return
    end
    G.later(ATTACH_MS, function() tryAttach(state) end)
  end

  -- The screen is set up for a world (an existing one, or the one about to be made).
  function Mn.setup(menu, directory, isNew)
    local name = fullName(menu)
    if not name then return end
    for other, st in pairs(screens) do
      if other ~= name and not G.valid(st.menu) then drop(other) end
    end
    local id = R.worldKey(directory)
    if not id and isNew ~= true then
      drop(name)
      X.log("World Settings: the selected world could not be identified, Reprisal's rows are not shown")
      return
    end
    local old = screens[name]
    local draft, own = X.world.get(id)
    local state = { menu = menu, name = name, world = id, isNew = isNew == true, draft = draft, own = own,
      rows = old and old.rows or {}, dirty = false, tries = 0, previous = R.worldKey(G.worldId()) }
    screens[name] = state
    tryAttach(state)
  end

  -- One of this file's rows changed under the player's hand: the draft follows, and the game is told the settings were edited.
  function Mn.changed(row, raw)
    local name = fullName(row)
    local e = name and owned[name]
    if not e then return end   -- one of the game's own rows
    local state = screens[e.screen]
    if not state or state.busy or not state.ready then return end
    local f = e.field
    local candidate = {}
    for k, v in pairs(state.draft) do candidate[k] = v end
    candidate[f.key] = raw
    local v = R.worldClean(candidate, state.draft)[f.key]
    if f.kind == "slider" then
      if raw ~= v then
        state.busy = true
        pcall(function() row:SetupIntValue(v, f.min, f.max) end)
        state.busy = false
      end
      paint(row, f, v)
    end
    if state.draft[f.key] == v then return end
    state.draft[f.key] = v
    state.dirty = true
    local menu = state.menu
    if G.valid(menu) and fullName(menu) == state.name then
      menu.IsEditedSettingFlag = true
      menu.IsEditedInCustomSetting = true
    end
  end

  -- The game's slider writes its bare number after telling the row: put "5%" or "Off" back.
  function Mn.sliderUpdated(slider)
    local rowName = sliders[fullName(slider) or ""]
    local e = rowName and owned[rowName]
    local state = e and screens[e.screen]
    if state and state.ready and not state.busy and G.valid(e.row) and fullName(e.row) == rowName then
      paint(e.row, e.field, state.draft[e.field.key])
    end
  end

  function Mn.constructed(row)
    local name = fullName(row)
    -- a moved game row built again: its look may be reset after place() replayed it, so replay it once more, from a timer
    if name and moved[name] then G.later(0, function() if G.valid(row) and fullName(row) == name then
      local ok, err = pcall(replay, row)
      if not ok then X.log("World Settings: a moved row could not be set again: " .. tostring(err)) end
    end end) end
    local e = name and owned[name]
    local state = e and screens[e.screen]
    if state then paint(row, e.field, state.draft[e.field.key]) end
  end

  local function copy(t)
    local out = {}
    for k, v in pairs(t) do out[k] = v end
    return out
  end

  local function keep(id, draft, what)
    local ok, why = X.world.save(id, draft)
    if ok then X.log("World Settings: Reprisal's values are kept for " .. what .. ": " .. R.worldLine(draft))
    else X.log("World Settings: Reprisal's values were NOT kept for " .. what .. ": " .. tostring(why)) end
    return ok
  end

  -- The game saved the settings of an existing world: the draft is kept, from a queued timer, when the player changed it.
  function Mn.saved(outer, success)
    if success ~= true then return end
    local menu = G.readObj(outer, "WBP_Title_WorldSettings")
    local state = menu and screens[fullName(menu) or ""]
    if not (state and state.world and state.dirty) then return end
    local id, draft = state.world, copy(state.draft)
    state.dirty = false
    if not G.later(0, function() keep(id, draft, "the selected world") end) then
      X.log("World Settings: the game-thread timer could not be set, Reprisal's values were NOT kept")
    end
  end

  local function pollNew()
    local p = pendingNew
    if not p then return end
    local id = R.worldKey(G.worldId())
    if id and id ~= p.previous then
      pendingNew = nil
      keep(id, p.draft, "the new world")
      return
    end
    p.tries = p.tries + 1
    if p.tries >= NEW_TRIES then
      pendingNew = nil
      X.log("World Settings: the new world was not seen to start, Reprisal's values were NOT kept for it")
      return
    end
    G.later(NEW_MS, pollNew)
  end

  -- A new world starts: it has no save folder yet. The draft waits until the game names the world, when the player changed it.
  function Mn.newGame(outer)
    local menu = G.readObj(outer, "WBP_Title_WorldSettings")
    local state = menu and screens[fullName(menu) or ""]
    if not (state and state.isNew and state.dirty) then return end
    local first = pendingNew == nil
    pendingNew = { draft = copy(state.draft), previous = state.previous, tries = 0 }
    state.dirty = false
    if first then G.later(NEW_MS, pollNew) end
  end

  -- ---------------------------------------------------------------- hooks

  local function hook(path, callback)
    if hooked[path] then return end
    local f = G.find(path)
    if not f then return end
    local okf, flags = pcall(function() return f:GetFunctionFlags() end)
    if not okf or type(flags) ~= "number" or (flags & FUNC_NATIVE) ~= 0 then
      hooked[path] = true
      X.log("World Settings: a hook is NOT registered (a native function cannot be ruled out): " .. (path:match(":(.+)$") or path))
      return
    end
    local ok, err = pcall(RegisterHook, path, function(...)
      local args = table.pack(...)
      local okc, why = pcall(callback, args)
      if not okc then pcall(X.log, "World Settings: a callback failed: " .. tostring(why)) end
    end)
    if ok then hooked[path] = true else X.log("World Settings: a hook could not be registered: " .. tostring(err)) end
  end

  local function arg(args, i)
    if args.n < i or args[i] == nil then return nil end
    local ok, v = pcall(function() return args[i]:get() end)
    if ok then return v end
    return nil
  end

  local function text(v)
    if type(v) == "string" then return v end
    local ok, s = pcall(function() return v:ToString() end)
    if ok and type(s) == "string" then return s end
    return nil
  end

  -- Register what is loaded and not registered yet. Called when the game makes a World Settings screen, and once at start.
  function Mn.installHooks()
    local P = Mn.PATHS
    hook(P.setup, function(a) Mn.setup(arg(a, 1), text(arg(a, 5)), arg(a, 3)) end)
    hook(P.slider, function(a) Mn.changed(arg(a, 1), arg(a, 2)) end)
    hook(P.switch, function(a) Mn.changed(arg(a, 1), arg(a, 2) == true) end)
    hook(P.construct, function(a) Mn.constructed(arg(a, 1)) end)
    hook(P.saved, function(a) Mn.saved(arg(a, 1), arg(a, 2)) end)
    hook(P.newGame, function(a) Mn.newGame(arg(a, 1)) end)
    for _, path in ipairs(P.display) do hook(path, function(a) Mn.sliderUpdated(arg(a, 1)) end) end
  end

  -- Called once, from the first game-thread tick.
  function Mn.begin()
    local ok, err = pcall(NotifyOnNewObject, WATCHED, function()
      guard("the hooks of the screen", Mn.installHooks)
    end)
    if not ok then X.log("World Settings: the screen cannot be watched for (" .. tostring(err) .. "): Reprisal's rows will not show") end
    guard("the hooks of the screen", Mn.installHooks)
  end

  X.menu = Mn
  return Mn
end
