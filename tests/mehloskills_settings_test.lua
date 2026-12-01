-- Tests for MehloSkills/Settings.lua. Loads Data.lua and Settings.lua into
-- a fresh namespace with a fake Settings API. Tests that PLAYER_LOGIN
-- registers the category and checkbox with the right variable and default,
-- and that a client without Settings does not error.

local ns = {}

local dataChunk = loadfile("MehloSkills/Data.lua")
assert(dataChunk, "cannot load MehloSkills/Data.lua")
dataChunk("MehloSkills", ns)
assert(type(ns.Skills) == "table", "Data.lua did not define ns.Skills")

-- Store original globals to restore after each test.
local _G_Settings = _G.Settings
local _G_CreateFrame = _G.CreateFrame

local tests = {}

-- Save and restore globals between tests. Restores every replaced global
-- even on failure by using a protected restore block.
local function saveGlobals()
    local saved = {}
    if _G.Settings then
        saved.Settings = _G.Settings
    end
    if _G.CreateFrame then
        saved.CreateFrame = _G.CreateFrame
    end
    return saved
end

local function restoreGlobals(saved)
    local ok = pcall(function()
        _G.Settings = saved.Settings
        _G.CreateFrame = saved.CreateFrame
        -- Remove any added globals.
        if not saved.Settings then
            _G.Settings = nil
        end
        if not saved.CreateFrame then
            _G.CreateFrame = nil
        end
    end)
    if not ok then
        -- Force restore even on error.
        _G.Settings = saved.Settings
        _G.CreateFrame = saved.CreateFrame
        if not saved.Settings then
            _G.Settings = nil
        end
        if not saved.CreateFrame then
            _G.CreateFrame = nil
        end
    end
end

function tests.RegisterCategoryCreatesCheckbox(_, assert_eq)
    local saved = saveGlobals()
    local registeredCategory
    local registeredSettings = {}
    local callbacks = {}
    local usedTable

    -- Fake Settings API.
    _G.Settings = {
        RegisterVerticalLayoutCategory = function(name)
            registeredCategory = name
            return { name = name }
        end,
        RegisterAddOnSetting = function(category, variable, key, table, varType, name, default)
            usedTable = table
            registeredSettings[#registeredSettings + 1] = {
                variable = variable,
                key = key,
                varType = varType,
                name = name,
                default = default,
            }
            local setting = {
                SetValueChangedCallback = function(_, cb)
                    callbacks[#callbacks + 1] = cb
                end,
            }
            return setting
        end,
        CreateCheckbox = function(_, setting, tooltip)
            setting.tooltip = tooltip
        end,
        RegisterAddOnCategory = function() end,
    }

    -- A basic CreateFrame that returns an object to set on ns (not needed
    -- for this test, but the Settings.lua creates one at load).
    _G.CreateFrame = function()
        return {
            RegisterEvent = function() end,
            SetScript = function() end,
        }
    end

    -- Load Settings.lua.
    ns.db = { settings = { showRotation = true } }
    local settingChunk = loadfile("MehloSkills/Settings.lua")
    assert(settingChunk, "cannot load MehloSkills/Settings.lua")
    settingChunk("MehloSkills", ns)
    assert(type(ns.Settings) == "table", "Settings.lua did not define ns.Settings")

    -- Activate: PLAYER_LOGIN fires.
    ns.Settings.ApplyOnLoad()

    assert_eq(registeredCategory, "Mehlo Skills", "category name is 'Mehlo Skills'")
    assert_eq(#registeredSettings, 1, "one setting registered")
    local s = registeredSettings[1]
    assert_eq(s.variable, "MEHLOSKILLS_SHOW_ROTATION", "variable is MEHLOSKILLS_SHOW_ROTATION")
    assert_eq(s.key, "showRotation", "key is showRotation")
    assert_eq(s.varType, "boolean", "var type is boolean")
    assert_eq(s.default, true, "default is true")
    assert_eq(s.name, "Show the priority strip", "name is 'Show the priority strip'")
    assert_eq(#callbacks, 1, "one callback registered")
    -- The checkbox writes to the saved settings table (ns.db.settings).
    assert_eq(usedTable, ns.db.settings, "checkbox uses the saved settings table")

    -- Clean up: remove the Settings module from the test namespace.
    ns.Settings = nil
    restoreGlobals(saved)
end

function tests.NoSettingsApiDoesNotError(_, assert_eq)
    local saved = saveGlobals()
    _G.Settings = nil

    -- A basic CreateFrame.
    _G.CreateFrame = function()
        return {
            RegisterEvent = function() end,
            SetScript = function() end,
        }
    end

    ns.db = { settings = {} }
    local settingChunk = loadfile("MehloSkills/Settings.lua")
    assert(settingChunk, "cannot load MehloSkills/Settings.lua")
    local ok, err = pcall(settingChunk, "MehloSkills", ns)
    assert_eq(ok, true, "Settings loads without error when Settings API is absent")
    if ok then
        -- Calling ApplyOnLoad should also not error.
        ok, err = pcall(ns.Settings.ApplyOnLoad)
        assert_eq(ok, true, "ApplyOnLoad does not error without Settings API")
    end

    ns.Settings = nil
    restoreGlobals(saved)
end

function tests.CallbackRefreshesUI(_, assert_eq)
    local saved = saveGlobals()
    local refreshed = false
    local registeredSetting

    _G.Settings = {
        RegisterVerticalLayoutCategory = function()
            return {}
        end,
        RegisterAddOnSetting = function(_, variable, key, tbl, vt, name, default)
            registeredSetting = { variable = variable, key = key, tbl = tbl }
            return {
                SetValueChangedCallback = function(_, cb)
                    -- Fake that ns.SkillsUI exists.
                    ns.SkillsUI = { Refresh = function() refreshed = true end }
                    cb()
                end,
            }
        end,
        CreateCheckbox = function() end,
        RegisterAddOnCategory = function() end,
    }

    _G.CreateFrame = function()
        return {
            RegisterEvent = function() end,
            SetScript = function() end,
        }
    end

    ns.db = { settings = {} }
    local settingChunk = loadfile("MehloSkills/Settings.lua")
    assert(settingChunk, "cannot load MehloSkills/Settings.lua")
    settingChunk("MehloSkills", ns)

    ns.Settings.ApplyOnLoad()

    assert_eq(refreshed, true, "Settings callback refreshes SkillsUI")
    assert_eq(registeredSetting.key, "showRotation", "the setting key is showRotation")

    -- Clean up.
    ns.Settings = nil
    ns.SkillsUI = nil
    restoreGlobals(saved)
end

function tests.CheckboxBackedBySavedSettings(_, assert_eq)
    local saved = saveGlobals()
    local backingTable

    _G.Settings = {
        RegisterVerticalLayoutCategory = function()
            return {}
        end,
        RegisterAddOnSetting = function(_, _, _, tbl)
            backingTable = tbl
            return {
                SetValueChangedCallback = function() end,
            }
        end,
        CreateCheckbox = function() end,
        RegisterAddOnCategory = function() end,
    }

    _G.CreateFrame = function()
        return {
            RegisterEvent = function() end,
            SetScript = function() end,
        }
    end

    -- Setup a db with settings, then register.
    ns.db = { settings = { showRotation = true } }
    local settingChunk = loadfile("MehloSkills/Settings.lua")
    assert(settingChunk, "cannot load MehloSkills/Settings.lua")
    settingChunk("MehloSkills", ns)

    ns.Settings.ApplyOnLoad()

    assert_eq(type(backingTable), "table", "backing table exists")
    assert_eq(backingTable.showRotation, true, "backing table is ns.db.settings with showRotation")

    -- Clean up.
    ns.Settings = nil
    restoreGlobals(saved)
end

function tests.SettingsApiErrorsDontBreakHandler(_, assert_eq)
    local saved = saveGlobals()
    local caughtFromPcall

    _G.Settings = {
        RegisterVerticalLayoutCategory = function()
            error("intentional Settings error")
        end,
        RegisterAddOnSetting = function() end,
        CreateCheckbox = function() end,
        RegisterAddOnCategory = function() end,
    }

    _G.CreateFrame = function()
        return {
            RegisterEvent = function() end,
            SetScript = function() end,
        }
    end

    ns.db = { settings = {} }
    local settingChunk = loadfile("MehloSkills/Settings.lua")
    assert(settingChunk, "cannot load MehloSkills/Settings.lua")
    settingChunk("MehloSkills", ns)
    assert(type(ns.Settings) == "table", "Settings.lua did not define ns.Settings")

    -- The ApplyOnLoad wraps in pcall, so an error in RegisterVerticalLayoutCategory
    -- should not propagate.
    local ok, err = pcall(ns.Settings.ApplyOnLoad)
    assert_eq(ok, true, "ApplyOnLoad does not error even when Settings API errors")
    -- The handler should still exist and not have been broken.
    assert_eq(type(ns.Settings.RegisterCategory), "function", "RegisterCategory still callable")

    ns.Settings = nil
    restoreGlobals(saved)
end

return tests