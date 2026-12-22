-- Tests for the keyboard lockdown behaviour of MehloSkills/UI.lua.
-- Bug: UI.lua calls frame:SetPropagateKeyboardInput from the OnKeyDown
-- script, and the client forbids that call during combat lockdown.
-- Required behaviour: never call it in lockdown; the window's keyboard
-- is off (EnableKeyboard(false)) after PLAYER_REGEN_DISABLED, when the
-- window is built in combat, and when it is shown (OnShow) in combat;
-- it is on again after PLAYER_REGEN_ENABLED, and on when built or shown
-- out of combat.
--
-- Every test loads the addon the way tests/mehloskills_ui_test.lua does
-- (same files, same order, into a private namespace), but inside
-- buildWindow(world), so every test gets a fresh namespace and a fresh
-- window: UI.lua builds its frame once per load.

-- Globals the load or the tests touch; each test saves them all before
-- its body runs and restores them all afterwards, also on failure.
local GLOBAL_NAMES = {
    "CreateFrame", "InCombatLockdown", "UISpecialFrames", "SlashCmdList",
    "MehloSkillsFrame", "MehloSkills_Toggle", "MehloSkills_OnCompartmentClick",
    "MehloSkills_OpenFishPlan", "MehloSkillsDB",
}

-- Runs body with every global saved and restores them afterwards, even
-- when body raised, then re-raises the error so the runner reports it.
local function withGlobals(body)
    local saved = {}
    for _, name in ipairs(GLOBAL_NAMES) do
        saved[name] = _G[name]
    end
    local ok, err = pcall(body)
    for _, name in ipairs(GLOBAL_NAMES) do
        _G[name] = saved[name]
    end
    if not ok then
        error(err, 2)
    end
end

-- Permissive fake frame: every field (a child like .Inset or a method)
-- is the fake itself, and calling it returns the fake, so
-- frame:Method() and frame.Child:Method() both work.
local function permissiveFake()
    local fake
    fake = setmetatable({}, {
        __index = function() return fake end,
        __call = function() return fake end,
    })
    return fake
end

-- Builds the addon in a fresh namespace and toggles the window open, so
-- UI.lua builds its main frame. The recording main frame answers the
-- scripts, events and keyboard calls the tests assert on; every other
-- CreateFrame call gets the permissive fake.
local function buildWindow(world)
    local mainFrame = permissiveFake()
    local scripts = {}
    local events = {}

    -- Real functions on the main frame; stored as fields so the
    -- permissive __index only answers the rest.
    mainFrame.SetScript = function(_, name, fn)
        scripts[name] = fn
    end
    mainFrame.RegisterEvent = function(_, event)
        events[#events + 1] = event
    end
    mainFrame.EnableKeyboard = function(_, on)
        world.keyboard = on
    end
    mainFrame.SetPropagateKeyboardInput = function(_, value)
        world.calls = world.calls + 1
        world.last = value
        if world.lockdown then
            world.violations = world.violations + 1
            error("restricted in combat")
        end
    end
    mainFrame.IsShown = function() return false end

    _G.CreateFrame = function(_, _, _, template, ...)
        if template == "ButtonFrameTemplate" then
            return mainFrame
        end
        return permissiveFake()
    end
    _G.InCombatLockdown = function() return world.lockdown end
    _G.UISpecialFrames = {}
    _G.SlashCmdList = {}

    -- The addon files, in the order tests/mehloskills_ui_test.lua loads
    -- them, each into a private namespace.
    local ns = {}
    local files = {
        "Data", "Stock", "Knowers", "RecipeMaterials", "RecipePane",
        "ProfFormat", "ProfMaterials", "ProfPane", "ProfList", "UI",
        "Rotations",
    }
    for _, name in ipairs(files) do
        local chunk = loadfile("MehloSkills/" .. name .. ".lua")
        assert(chunk, "cannot load MehloSkills/" .. name .. ".lua")
        chunk("MehloSkills", ns)
    end
    assert(type(ns.SkillsUI) == "table", "UI.lua did not define ns.SkillsUI")

    -- Building happens on the first Toggle.
    ns.SkillsUI.Toggle()

    return {
        ns = ns,
        frame = mainFrame,
        scripts = scripts,
        events = events,
    }
end

local tests = {}

-- 1. Built out of combat: keyboard on, both regen events registered,
--    and an unrelated key propagates.
function tests.BuiltOutOfCombatEnablesKeyboardAndRegistersRegenEvents(ns, assert_eq)
    withGlobals(function()
        local world = { lockdown = false, calls = 0, violations = 0 }
        local built = buildWindow(world)
        assert_eq(world.keyboard, true, "keyboard on after build out of combat")

        local foundDisabled, foundEnabled = false, false
        for _, event in ipairs(built.events) do
            if event == "PLAYER_REGEN_DISABLED" then
                foundDisabled = true
            elseif event == "PLAYER_REGEN_ENABLED" then
                foundEnabled = true
            end
        end
        assert_eq(foundDisabled, true, "PLAYER_REGEN_DISABLED registered")
        assert_eq(foundEnabled, true, "PLAYER_REGEN_ENABLED registered")

        built.scripts.OnKeyDown(built.frame, "A")
        assert_eq(world.calls, 1, "one propagate call")
        assert_eq(world.last, true, "an unrelated key propagates")
        assert_eq(world.violations, 0, "no restricted call out of combat")
    end)
end

-- 2. The regen-disabled event fires while lockdown is still false (the
--    event arrives before the lockdown starts): keyboard off, and keys
--    pressed once lockdown starts never touch the restricted call.
function tests.RegenDisabledTurnsKeyboardOffAndOnKeyDownNeverPropagatesInLockdown(ns, assert_eq)
    withGlobals(function()
        local world = { lockdown = false, calls = 0, violations = 0 }
        local built = buildWindow(world)

        built.scripts.OnEvent(built.frame, "PLAYER_REGEN_DISABLED")
        assert_eq(world.keyboard, false, "keyboard off after PLAYER_REGEN_DISABLED")

        world.lockdown = true
        for _, key in ipairs({ "UP", "DOWN", "A" }) do
            pcall(built.scripts.OnKeyDown, built.frame, key)
        end
        assert_eq(world.violations, 0, "no restricted call in lockdown")
        assert_eq(world.calls, 0, "no propagate call at all in lockdown")

        world.lockdown = false
        built.scripts.OnEvent(built.frame, "PLAYER_REGEN_ENABLED")
        assert_eq(world.keyboard, true, "keyboard on again after PLAYER_REGEN_ENABLED")
    end)
end

-- 3. Built while the lockdown already holds: keyboard off at build, and
--    a key pressed in lockdown never touches the restricted call; the
--    regen-enabled event turns the keyboard back on.
function tests.BuiltInLockdownStartsWithKeyboardOff(ns, assert_eq)
    withGlobals(function()
        local world = { lockdown = true, calls = 0, violations = 0 }
        local built = buildWindow(world)
        assert_eq(world.keyboard, false, "keyboard off when built in combat")

        pcall(built.scripts.OnKeyDown, built.frame, "A")
        assert_eq(world.violations, 0, "no restricted call in lockdown")
        assert_eq(world.calls, 0, "no propagate call at all in lockdown")

        world.lockdown = false
        built.scripts.OnEvent(built.frame, "PLAYER_REGEN_ENABLED")
        assert_eq(world.keyboard, true, "keyboard on again after PLAYER_REGEN_ENABLED")
    end)
end

-- 4. Shown in combat: the OnShow script turns the keyboard off; shown
--    again out of combat it turns back on.
function tests.OnShowMatchesLockdown(ns, assert_eq)
    withGlobals(function()
        local world = { lockdown = false, calls = 0, violations = 0 }
        local built = buildWindow(world)

        world.lockdown = true
        pcall(built.scripts.OnShow, built.frame)
        assert_eq(world.keyboard, false, "keyboard off when shown in combat")

        world.lockdown = false
        pcall(built.scripts.OnShow, built.frame)
        assert_eq(world.keyboard, true, "keyboard on when shown out of combat")
    end)
end

return tests
