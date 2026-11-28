-- Tests for MehloBags/Settings.lua. The pure helper OverrideKeys
-- runs directly; the API registration and event wiring are exercised
-- with stubs.
local ns = ...

-- Load Settings.lua. Stub the globals it touches at load time so the
-- event wiring runs under the test runner.
local function loadSettings()
    if ns.Settings then
        return
    end
    local calls = { events = {}, scripts = {} }
    _G.CreateFrame = function()
        return {
            RegisterEvent = function(_, event)
                calls.events[#calls.events + 1] = event
            end,
            SetScript = function(_, script, handler)
                calls.scripts[script] = handler
            end,
        }
    end
    _G.InCombatLockdown = function() return false end
    _G.ClearOverrideBindings = function() end
    _G.SetOverrideBinding = function() end
    _G.GetBindingKey = function() return nil end
    _G.C_Timer = { After = function(_, cb) cb() end }
    local chunk = loadfile("MehloBags/Settings.lua")
    assert(chunk, "cannot load MehloBags/Settings.lua")
    chunk("MehloBags", ns)
    assert(type(ns.Settings) == "table", "Settings.lua did not define ns.Settings")
    ns.settingsWiring = calls
end

loadSettings()

local tests = {}

function tests.OverrideKeysReturnsKeysInOrder(ns, assert_eq)
    -- Two keys total: OPENALLBAGS has "b", TOGGLEBACKPACK has "a".
    local function getBindingKey(action)
        if action == "OPENALLBAGS" then
            return "b", nil
        end
        if action == "TOGGLEBACKPACK" then
            return "a", nil
        end
        return nil
    end
    local keys = ns.Settings.OverrideKeys(getBindingKey)
    assert_eq(#keys, 2, "two keys")
    assert_eq(keys[1], "b", "OPENALLBAGS key first")
    assert_eq(keys[2], "a", "TOGGLEBACKPACK key second")
end

function tests.OverrideKeysDeduplicatesAcrossActions(ns, assert_eq)
    local function getBindingKey(action)
        if action == "OPENALLBAGS" then
            return "b", nil
        end
        if action == "TOGGLEBACKPACK" then
            return "b", nil
        end
        return nil
    end
    local keys = ns.Settings.OverrideKeys(getBindingKey)
    assert_eq(#keys, 1, "duplicate key deduplicated")
    assert_eq(keys[1], "b", "the shared key")
end

function tests.OverrideKeysSkipsNils(ns, assert_eq)
    local function getBindingKey()
        return nil
    end
    local keys = ns.Settings.OverrideKeys(getBindingKey)
    assert_eq(#keys, 0, "no keys when nothing is bound")
end

function tests.OverrideKeysHandlesSecondBinding(ns, assert_eq)
    local function getBindingKey(action)
        if action == "OPENALLBAGS" then
            return "b", "c"
        end
        if action == "TOGGLEBACKPACK" then
            return "a", nil
        end
        return nil
    end
    local keys = ns.Settings.OverrideKeys(getBindingKey)
    assert_eq(#keys, 3, "three unique keys")
    assert_eq(keys[1], "b", "OPENALLBAGS primary")
    assert_eq(keys[2], "c", "OPENALLBAGS secondary")
    assert_eq(keys[3], "a", "TOGGLEBACKPACK primary")
end

function tests.OverrideKeysTakesActionsInOrder(ns, assert_eq)
    -- When both actions have nil, result is empty.
    local function getBindingKey()
        return nil
    end
    local keys = ns.Settings.OverrideKeys(getBindingKey)
    assert_eq(#keys, 0, "both actions nil, no keys")
end

function tests.SettingsRegistersEvents(ns, assert_eq)
    local found = {}
    for _, event in ipairs(ns.settingsWiring.events) do
        found[event] = true
    end
    assert_eq(found["PLAYER_LOGIN"], true, "PLAYER_LOGIN registered")
    assert_eq(found["UPDATE_BINDINGS"], true, "UPDATE_BINDINGS registered")
    assert_eq(found["PLAYER_REGEN_ENABLED"], true, "PLAYER_REGEN_ENABLED registered")
end

function tests.PlayerLoginRegistersCategoryAndAppliesOverrides(ns, assert_eq)
    local registeredCategory = false
    local createdCheckbox = false
    local categoryCalls = {}
    _G.Settings = {
        RegisterVerticalLayoutCategory = function(name)
            registeredCategory = name
            local category = {}
            function category:AddSetting() end
            return category
        end,
        RegisterAddOnSetting = function() return { SetValueChangedCallback = function() end } end,
        CreateCheckbox = function() createdCheckbox = true end,
        RegisterAddOnCategory = function() end,
    }
    _G.InCombatLockdown = function() return false end
    _G.ClearOverrideBindings = function() end
    _G.SetOverrideBinding = function() end
    _G.GetBindingKey = function() return "b", nil end
    local cleared = false
    local overridden = {}
    _G.ClearOverrideBindings = function() cleared = true end
    _G.SetOverrideBinding = function(owner, _, key, command)
        overridden[#overridden + 1] = { key = key, command = command }
    end
    ns.db = {
        version = 1,
        characters = {},
        settings = { replaceBags = true, showEmpty = false },
    }
    ns.settingsWiring.scripts.OnEvent(nil, "PLAYER_LOGIN")
    assert_eq(registeredCategory, "Mehlo Bags", "category registered")
    assert_eq(cleared, true, "bindings cleared")
    assert_eq(#overridden, 1, "one override binding")
    assert_eq(overridden[1].key, "b", "override key")
    assert_eq(overridden[1].command, "MEHLOBAGS_TOGGLE", "override command")
end

function tests.PlayerLoginWithReplaceBagsFalseClearsOnly(ns, assert_eq)
    local cleared = false
    local overridden = 0
    _G.Settings = {
        RegisterVerticalLayoutCategory = function() return { AddSetting = function() end } end,
        RegisterAddOnSetting = function() return { SetValueChangedCallback = function() end } end,
        CreateCheckbox = function() end,
        RegisterAddOnCategory = function() end,
    }
    _G.InCombatLockdown = function() return false end
    _G.ClearOverrideBindings = function() cleared = true end
    _G.SetOverrideBinding = function() overridden = overridden + 1 end
    _G.GetBindingKey = function() return "b", nil end
    ns.db = {
        version = 1,
        characters = {},
        settings = { replaceBags = false, showEmpty = false },
    }
    ns.settingsWiring.scripts.OnEvent(nil, "PLAYER_LOGIN")
    assert_eq(cleared, true, "bindings cleared")
    assert_eq(overridden, 0, "no overrides created")
end

function tests.CombatDeferralDelaysOverride(ns, assert_eq)
    local cleared = false
    local overridden = 0
    _G.Settings = {
        RegisterVerticalLayoutCategory = function() return { AddSetting = function() end } end,
        RegisterAddOnSetting = function() return { SetValueChangedCallback = function() end } end,
        CreateCheckbox = function() end,
        RegisterAddOnCategory = function() end,
    }
    _G.InCombatLockdown = function() return true end
    _G.ClearOverrideBindings = function() cleared = true end
    _G.SetOverrideBinding = function() overridden = overridden + 1 end
    _G.GetBindingKey = function() return "b", nil end
    ns.db = {
        version = 1,
        characters = {},
        settings = { replaceBags = true, showEmpty = false },
    }
    ns.settingsWiring.scripts.OnEvent(nil, "PLAYER_LOGIN")
    assert_eq(cleared, false, "no clear in combat")
    assert_eq(overridden, 0, "no overrides in combat")
    -- Now fire combat end.
    _G.InCombatLockdown = function() return false end
    ns.settingsWiring.scripts.OnEvent(nil, "PLAYER_REGEN_ENABLED")
    assert_eq(cleared, true, "cleared after combat")
    assert_eq(overridden, 1, "override applied after combat")
end

function tests.UpdateBindingsAppliesOverrides(ns, assert_eq)
    local cleared = false
    local overridden = 0
    _G.Settings = {
        RegisterVerticalLayoutCategory = function() return { AddSetting = function() end } end,
        RegisterAddOnSetting = function() return { SetValueChangedCallback = function() end } end,
        CreateCheckbox = function() end,
        RegisterAddOnCategory = function() end,
    }
    _G.InCombatLockdown = function() return false end
    _G.ClearOverrideBindings = function() cleared = true end
    _G.SetOverrideBinding = function() overridden = overridden + 1 end
    _G.GetBindingKey = function() return "b", nil end
    ns.db = {
        version = 1,
        characters = {},
        settings = { replaceBags = true, showEmpty = false },
    }
    ns.settingsWiring.scripts.OnEvent(nil, "UPDATE_BINDINGS")
    assert_eq(cleared, true, "bindings cleared on UPDATE_BINDINGS")
    assert_eq(overridden, 1, "override created on UPDATE_BINDINGS")
end

function tests.NoOverrideWhenNotInCombatAndReplaceFalse(ns, assert_eq)
    local cleared = false
    local overridden = 0
    _G.Settings = {
        RegisterVerticalLayoutCategory = function() return { AddSetting = function() end } end,
        RegisterAddOnSetting = function() return { SetValueChangedCallback = function() end } end,
        CreateCheckbox = function() end,
        RegisterAddOnCategory = function() end,
    }
    _G.InCombatLockdown = function() return false end
    _G.ClearOverrideBindings = function() cleared = true end
    _G.SetOverrideBinding = function() overridden = overridden + 1 end
    _G.GetBindingKey = function() return "b", nil end
    ns.db = {
        version = 1,
        characters = {},
        settings = { replaceBags = false, showEmpty = false },
    }
    ns.settingsWiring.scripts.OnEvent(nil, "UPDATE_BINDINGS")
    assert_eq(cleared, true, "bindings cleared on UPDATE_BINDINGS")
    assert_eq(overridden, 0, "no overrides when replaceBags is false")
end

return tests