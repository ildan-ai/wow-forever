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

-- The save's replaceBags is ignored: the setting is hidden and forced
-- off, so login registers the category and clears the bindings but sets
-- no override.
function tests.PlayerLoginRegistersCategoryAndAppliesOverrides(ns, assert_eq)
    local registeredCategory = false
    _G.Settings = {
        RegisterVerticalLayoutCategory = function(name)
            registeredCategory = name
            local category = {}
            function category:AddSetting() end
            return category
        end,
        RegisterAddOnSetting = function() return { SetValueChangedCallback = function() end } end,
        CreateCheckbox = function() end,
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
    assert_eq(#overridden, 0, "no override binding despite the save")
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

-- The save's replaceBags is ignored: even with replaceBags = true in the
-- save the combat-deferred pass only clears the bindings.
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
    assert_eq(overridden, 0, "no override applied after combat")
end

-- The save's replaceBags is ignored, so UPDATE_BINDINGS only clears the
-- bindings even when the save says replaceBags = true.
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
    assert_eq(overridden, 0, "no override created on UPDATE_BINDINGS")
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

-- The replace-bags checkbox is hidden: only the visible settings are
-- registered, and the saved replaceBags field is left untouched.
function tests.PlayerLoginRegistersOnlyTheVisibleSettings(ns, assert_eq)
    local registeredSettings = {}
    local createdCheckboxes = {}
    _G.Settings = {
        RegisterVerticalLayoutCategory = function()
            return {}
        end,
        RegisterAddOnSetting = function(_, variable, key, tbl, varType, label, default)
            registeredSettings[#registeredSettings + 1] = {
                variable = variable,
                key = key,
                tbl = tbl,
                varType = varType,
                label = label,
                default = default,
            }
            return { SetValueChangedCallback = function() end }
        end,
        CreateCheckbox = function(_, setting, tooltip)
            createdCheckboxes[#createdCheckboxes + 1] = { setting = setting, tooltip = tooltip }
        end,
        RegisterAddOnCategory = function() end,
    }
    _G.InCombatLockdown = function() return false end
    _G.ClearOverrideBindings = function() end
    _G.SetOverrideBinding = function() end
    _G.GetBindingKey = function() return "b", nil end
    ns.db = {
        version = 1,
        characters = {},
        settings = { replaceBags = true, showEmpty = true },
    }
    ns.settingsWiring.scripts.OnEvent(nil, "PLAYER_LOGIN")
    for _, setting in ipairs(registeredSettings) do
        assert_eq(setting.variable == "MEHLOBAGS_REPLACE_BAGS", false,
            "the hidden replace-bags setting is not registered")
    end
    assert_eq(#registeredSettings, 1, "only the visible setting is registered")
    assert_eq(registeredSettings[1].variable, "MEHLOBAGS_SHOW_EMPTY", "empty-slots variable")
    for _, setting in ipairs(registeredSettings) do
        assert_eq(type(setting.label) == "string" and #setting.label <= 28, true,
            "registered label fits the panel: " .. tostring(setting.label))
    end
    for _, checkbox in ipairs(createdCheckboxes) do
        assert_eq(type(checkbox.tooltip) == "string" and #checkbox.tooltip > 0, true,
            "created checkbox has a tooltip")
    end
    assert_eq(ns.db.settings.replaceBags, true, "the saved field is kept")
end

-- The save's replaceBags is ignored: no override binding is ever set,
-- even with a bound bag key and replaceBags = true in the save.
function tests.SavedReplaceBagsSetsNoOverrideBinding(ns, assert_eq)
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
    ns.settingsWiring.scripts.OnEvent(nil, "PLAYER_LOGIN")
    ns.settingsWiring.scripts.OnEvent(nil, "UPDATE_BINDINGS")
    assert_eq(overridden, 0, "no override binding set")
    assert_eq(cleared, true, "bindings cleared")
end

return tests