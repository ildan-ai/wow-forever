-- Login bar tests: the bar must survive the client's own PLAYER_ENTERING_WORLD
-- pass, which hides every frame named in UISpecialFrames. The setup follows
-- mehlofishing_session_wiring_test.lua (put/restore for every _G field, named
-- frames recorded and restored) and loads the addon files into one namespace,
-- with the REAL Bar.lua instead of a stub. Some of these tests fail on the
-- current source on purpose: they describe how it should behave in game.

local G = _G
local saved = {}
local function put(name, value)
    if saved[name] == nil then saved[name] = { has = G[name] ~= nil, old = G[name] } end
    G[name] = value
end

-- The fake world the tests can flip: combat state, worn pole, pending timers.
local world = { combat = false, pole = false, timers = {}, named = {} }

-- A frame table whose unknown methods are no-ops (they answer nil), plus the
-- real methods the addon paths under test actually use.
local function newFrame(kind, name, parent, template)
    local f = { calls = {}, scripts = {}, hooks = {}, events = {}, attrs = {},
        kind = kind, name = name, parent = parent, template = template, shown = true }
    setmetatable(f, { __index = function(_, method)
        return function() return nil end
    end })
    function f:SetScript(scriptName, handler) self.scripts[scriptName] = handler end
    function f:GetScript(scriptName) return self.scripts[scriptName] end
    function f:HookScript(scriptName, handler) self.hooks[scriptName] = handler end
    function f:RegisterEvent(ev) self.events[ev] = true end
    function f:RegisterUnitEvent(ev) self.events[ev] = true end
    function f:Show()
        if not self.shown then
            self.shown = true
            if type(self.scripts.OnShow) == "function" then self.scripts.OnShow(self) end
        end
    end
    function f:Hide()
        if self.shown then
            self.shown = false
            if type(self.scripts.OnHide) == "function" then self.scripts.OnHide(self) end
        end
    end
    function f:IsShown() return self.shown == true end
    function f:CreateFontString(n, layer, font) return newFrame("FontString", n, f, nil) end
    function f:CreateTexture(n, layer) return newFrame("Texture", n, f, nil) end
    function f:GetWidth() return 360 end
    function f:GetHeight() return 572 end
    function f:GetStringWidth() return 10 end
    function f:GetStringHeight() return 10 end
    function f:GetPoint() return "CENTER", nil, "CENTER", 0, 0 end
    -- A named frame is reachable through _G, the way the client and the
    -- UISpecialFrames list find it. The old value is kept for the restore.
    if type(name) == "string" then
        if world.named[name] == nil then
            world.named[name] = { has = G[name] ~= nil, old = G[name] }
        end
        G[name] = f
    end
    return f
end

-- Put every global the loaded files touch, run fn, then put everything back,
-- also when fn raised.
local function withClient(fn)
    world.combat, world.pole, world.timers, world.named = false, false, {}, {}
    put("CreateFrame", function(kind, name, parent, template)
        return newFrame(kind, name, parent, template)
    end)
    put("UIParent", newFrame("Frame", "UIParent"))
    put("WorldFrame", newFrame("Frame", "WorldFrame"))
    put("UISpecialFrames", {})
    put("InCombatLockdown", function() return world.combat end)
    put("GetCVar", function() return nil end)
    put("SetCVar", function() return nil end)
    put("GetBindingKey", function() return nil end)
    put("SetOverrideBinding", function() return nil end)
    put("SetOverrideBindingSpell", function() return nil end)
    put("ClearOverrideBindings", function() return nil end)
    put("RegisterStateDriver", function() return nil end)
    put("IsMouseButtonDown", function() return false end)
    put("SlashCmdList", {})
    put("SLASH_MEHLOFISHING1", "/mehlofishing")
    put("C_Timer", { After = function(sec, fn2) world.timers[#world.timers + 1] = fn2 end })
    put("time", function() return 1000 end)
    put("GetRealZoneText", function() return "Durotar" end)
    put("UnitGUID", function() return "Player-1" end)
    put("UnitName", function() return "Mehl", "Oc" end)
    put("UnitClass", function() return nil, "Hunter" end)
    put("UnitLevel", function() return 7 end)
    put("GetInventoryItemID", function(_, slot)
        if world.pole and slot == 16 then return 6256 end
        return nil
    end)
    local ok, err = pcall(fn)
    for n, r in pairs(saved) do if r.has then G[n] = r.old else G[n] = nil end end
    for n, r in pairs(world.named) do if r.has then G[n] = r.old else G[n] = nil end end
    if not ok then error(err) end
end

-- Load the addon into one namespace, in the order the TOC loads it. Rows, Tabs,
-- PlanStop and Settings stay out: the bar paths here must work without them.
local function loadAll()
    local fish = {}
    for _, m in ipairs{ "Data", "Pick", "Catches", "Session", "Cvars", "Keys", "Env", "Core", "Bar", "UI" } do
        local chunk = assert(loadfile("MehloFishing/" .. m .. ".lua"), m)
        chunk("MehloFishing", fish)
    end
    return fish
end

-- The client model.

-- Deliver one event the way the client does, but only when the addon really
-- registered for it.
local function fire(fish, event)
    local frame = fish.Core.eventFrame
    if frame ~= nil and frame.events ~= nil and frame.events[event] then
        frame.scripts.OnEvent(frame, event)
    end
end

-- What the game's own PLAYER_ENTERING_WORLD handler does, and what the Escape
-- key does: hide every frame named in UISpecialFrames that is showing.
local function closeSpecial()
    for _, name in ipairs(G.UISpecialFrames) do
        local frame = G[name]
        if frame ~= nil and frame:IsShown() then
            frame:Hide()
        end
    end
end

-- Drain the timer queue, including timers queued by timers, at most ten rounds
-- so a self-rescheduling timer cannot hang the test.
local function runTimers()
    for _ = 1, 10 do
        local pending = world.timers
        world.timers = {}
        if #pending == 0 then return end
        for _, fn in ipairs(pending) do fn() end
    end
end

-- The world reload around the client's own close: which of the two runs first
-- decides whether the addon can keep the bar up.
local function enterWorld(fish, order)
    if order == "game_first" then
        closeSpecial()
        fire(fish, "PLAYER_ENTERING_WORLD")
    else
        fire(fish, "PLAYER_ENTERING_WORLD")
        closeSpecial()
    end
    runTimers()
end

local function login(fish, order)
    fire(fish, "PLAYER_LOGIN")
    enterWorld(fish, order)
end

local function loadingScreen(fish, order)
    fire(fish, "PLAYER_LEAVING_WORLD")
    enterWorld(fish, order)
end

-- Pole off and on: the world changes, then the addon hears the equipment event.
local function poleOff(fish)
    world.pole = false
    fire(fish, "PLAYER_EQUIPMENT_CHANGED")
end

local function poleOn(fish)
    world.pole = true
    fire(fish, "PLAYER_EQUIPMENT_CHANGED")
end

-- The scenarios. Each one runs for both orders, so the suffix below picks the
-- sequencing of the client's close against the addon's open.

local scenarios = {}

-- A pole worn at login opens the bar, whatever order the world events came in.
scenarios.login_with_pole_opens_the_bar = function(order, eq)
    withClient(function()
        put("MehloFishingDB", {})
        world.pole = true
        local fish = loadAll()
        login(fish, order)
        eq(fish.Bar.IsShown(), true, "bar open after login")
    end)
end

-- A loading screen after login is not a reason to close the bar. Asserted open
-- after the login and again after the loading screen, because the two steps
-- can fail differently.
scenarios.a_later_loading_screen_keeps_the_bar_open = function(order, eq)
    withClient(function()
        put("MehloFishingDB", {})
        world.pole = true
        local fish = loadAll()
        login(fish, order)
        eq(fish.Bar.IsShown(), true, "bar open after login")
        loadingScreen(fish, order)
        eq(fish.Bar.IsShown(), true, "bar still open after the loading screen")
    end)
end

-- A reload while in combat may not throw, whatever the bar does. The evaluation
-- in combat is a no-op by design, so the whole sequence must stay silent.
scenarios.a_reload_in_combat_does_not_error = function(order, eq)
    withClient(function()
        put("MehloFishingDB", {})
        world.pole = true
        local fish = loadAll()
        login(fish, order)
        world.combat = true
        local ok, err = pcall(loadingScreen, fish, order)
        eq(ok, true, "no error while reloading in combat" .. (ok and "" or (": " .. tostring(err))))
    end)
end

-- Closing with Escape is the player's own choice. The client closes UISpecialFrames
-- members, so the same close is modelled here; a later loading screen must not
-- undo the player's close and force the window back up.
scenarios.a_bar_closed_with_escape_stays_closed = function(order, eq)
    withClient(function()
        put("MehloFishingDB", {})
        world.pole = true
        local fish = loadAll()
        login(fish, order)
        eq(fish.Bar.IsShown(), true, "bar open after login")
        closeSpecial()
        eq(fish.Bar.IsShown(), false, "Escape closed the bar")
        loadingScreen(fish, order)
        eq(fish.Bar.IsShown(), false, "bar stays closed after the loading screen")
    end)
end

-- Same as the Escape case, but closed through the slash command: after login
-- the bar is open, so the empty slash command toggles it closed.
scenarios.a_bar_closed_with_the_slash_command_stays_closed = function(order, eq)
    withClient(function()
        put("MehloFishingDB", {})
        world.pole = true
        local fish = loadAll()
        login(fish, order)
        eq(fish.Bar.IsShown(), true, "bar open after login")
        fish.UI.Slash("")
        eq(fish.Bar.IsShown(), false, "slash command closed the bar")
        loadingScreen(fish, order)
        eq(fish.Bar.IsShown(), false, "bar stays closed after the loading screen")
    end)
end

-- Taking the pole off and putting it back on is a fresh transition: the closed
-- bar reopens, and a loading screen afterwards keeps it open.
scenarios.the_pole_going_back_on_reopens_a_closed_bar = function(order, eq)
    withClient(function()
        put("MehloFishingDB", {})
        world.pole = true
        local fish = loadAll()
        login(fish, order)
        closeSpecial()
        poleOff(fish)
        poleOn(fish)
        eq(fish.Bar.IsShown(), true, "pole back on reopens the bar")
        loadingScreen(fish, order)
        eq(fish.Bar.IsShown(), true, "bar stays open after the loading screen")
    end)
end

-- With the setting off nothing may open, not at login and not later. The save
-- already carries the player's choice, so EnsureDB keeps it.
scenarios.show_bar_off_opens_nothing = function(order, eq)
    withClient(function()
        put("MehloFishingDB", { settings = { showBar = false } })
        world.pole = true
        local fish = loadAll()
        login(fish, order)
        eq(fish.Bar.IsShown(), false, "no bar at login with the setting off")
        loadingScreen(fish, order)
        eq(fish.Bar.IsShown(), false, "no bar after the loading screen either")
    end)
end

-- Without a pole the bar starts closed, the slash command still opens it by
-- hand, and the next loading screen closes it again, since the client closes
-- UISpecialFrames members around every world entry.
scenarios.no_pole_opens_nothing = function(order, eq)
    withClient(function()
        put("MehloFishingDB", {})
        world.pole = false
        local fish = loadAll()
        login(fish, order)
        eq(fish.Bar.IsShown(), false, "no bar without a pole")
        fish.UI.Slash("")
        eq(fish.Bar.IsShown(), true, "slash command opens the bar by hand")
        loadingScreen(fish, order)
        eq(fish.Bar.IsShown(), false, "loading screen closed the hand-opened bar")
    end)
end

-- The interface being hidden (cinematics, the display menu, cutscenes) runs the
-- OnHide script while the frame itself never stops showing. That is not a
-- close: the bar must still be open once the world is entered again.
scenarios.hiding_the_whole_interface_is_not_a_close = function(order, eq)
    withClient(function()
        put("MehloFishingDB", {})
        world.pole = true
        local fish = loadAll()
        login(fish, order)
        eq(fish.Bar.IsShown(), true, "bar open after login")
        local bar = G.MehloFishingBar
        bar.scripts.OnHide(bar)
        eq(bar:IsShown(), true, "the frame never stopped showing")
        loadingScreen(fish, order)
        eq(fish.Bar.IsShown(), true, "bar open again after the loading screen")
    end)
end

-- A pole already worn at login is not a pole "going on": no session may start
-- from it, and a later loading screen changes nothing about that either.
scenarios.reopening_starts_no_session = function(order, eq)
    withClient(function()
        put("MehloFishingDB", {})
        world.pole = true
        local fish = loadAll()
        local count = 0
        local original = fish.Session.PoleOn
        fish.Session.PoleOn = function(...)
            count = count + 1
            return original(...)
        end
        login(fish, order)
        loadingScreen(fish, order)
        eq(count, 0, "no session opened by a pole already worn at login")
    end)
end

-- Build the runner table: every scenario twice, once per order.
local tests = {}
for name, run in pairs(scenarios) do
    for _, order in ipairs({ "game_first", "addon_first" }) do
        tests[name .. "_" .. order] = function(_, eq)
            run(order, eq)
        end
    end
end

return tests
