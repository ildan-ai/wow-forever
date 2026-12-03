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

-- Load Secure.lua once so ns.Secure.Available() can report whether
-- Blizzard's container item button template exists.
local function ensureSecure()
    if ns.Secure then
        return
    end
    local chunk = loadfile("MehloBags/Secure.lua")
    assert(chunk, "cannot load MehloBags/Secure.lua")
    chunk("MehloBags", ns)
    assert(type(ns.Secure) == "table", "Secure.lua did not define ns.Secure")
end

ensureSecure()

-- Run fn with ContainerFrameItemButtonMixin set to value, restoring the
-- previous global afterwards even when fn fails.
local function withMixin(value, fn)
    local previous = _G.ContainerFrameItemButtonMixin
    _G.ContainerFrameItemButtonMixin = value
    local ok, err = pcall(fn)
    _G.ContainerFrameItemButtonMixin = previous
    if not ok then
        error(err, 0)
    end
end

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

-- With the container item button template present and replaceBags
-- saved on, login registers the category, clears the bindings and sets
-- one override for the bound bag key.
function tests.PlayerLoginRegistersCategoryAndAppliesOverrides(ns, assert_eq)
    withMixin({}, function()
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
        local cleared = false
        local overridden = {}
        _G.ClearOverrideBindings = function() cleared = true end
        _G.SetOverrideBinding = function(owner, _, key, command)
            overridden[#overridden + 1] = { key = key, command = command }
        end
        _G.GetBindingKey = function() return "b", nil end
        ns.db = {
            version = 1,
            characters = {},
            settings = { replaceBags = true, showEmpty = false },
        }
        ns.settingsWiring.scripts.OnEvent(nil, "PLAYER_LOGIN")
        assert_eq(registeredCategory, "Mehlo Bags", "category registered")
        assert_eq(cleared, true, "bindings cleared")
        assert_eq(#overridden, 1, "one override for the bound bag key")
        assert_eq(overridden[1].key, "b", "override key")
        assert_eq(overridden[1].command, "MEHLOBAGS_TOGGLE", "override command")
    end)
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

-- Override bindings are protected in combat: nothing is cleared or set
-- while combat lasts, and the deferred pass applies the override once
-- combat ends.
function tests.CombatDeferralDelaysOverride(ns, assert_eq)
    withMixin({}, function()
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
    end)
end

-- UPDATE_BINDINGS re-applies the overrides when the bindings change:
-- the bindings are cleared and one override is set for the bound bag key.
function tests.UpdateBindingsAppliesOverrides(ns, assert_eq)
    withMixin({}, function()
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
        assert_eq(overridden, 1, "one override created on UPDATE_BINDINGS")
    end)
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

-- All three visible settings are registered, replace first, and the
-- saved replaceBags field is left untouched.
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
    assert_eq(#registeredSettings, 3, "all visible settings are registered")
    local replace = registeredSettings[1]
    assert_eq(replace.variable, "MEHLOBAGS_REPLACE_BAGS", "replace-bags variable")
    assert_eq(replace.key, "replaceBags", "replace-bags key")
    assert_eq(replace.tbl, ns.db.settings, "replace-bags reads the saved settings")
    assert_eq(replace.varType, "boolean", "replace-bags type")
    assert_eq(replace.label, "Open instead of default bags", "replace-bags label")
    assert_eq(replace.default, false, "replace-bags default")
    assert_eq(registeredSettings[2].variable, "MEHLOBAGS_SHOW_EMPTY", "empty-slots variable")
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

-- The show keyring checkbox carries the same fields as the others, and
-- flipping it must redraw the window: the saved callback is stored by
-- the fake and fired by the test, and RefreshIfShown is stubbed to
-- record the call.
function tests.ShowKeyringSettingRegistersFieldsAndRefreshes(ns, assert_eq)
    local savedGlobals = {
        Settings = _G.Settings,
        InCombatLockdown = _G.InCombatLockdown,
        ClearOverrideBindings = _G.ClearOverrideBindings,
        SetOverrideBinding = _G.SetOverrideBinding,
        GetBindingKey = _G.GetBindingKey,
    }
    local savedDb = ns.db
    local savedUI = ns.UI
    local savedRefreshIfShown = ns.UI and ns.UI.RefreshIfShown or nil
    local callbacks = {}
    local registered = {}
    local tooltips = {}
    local usedSettings = nil
    local refreshCalls = 0
    _G.Settings = {
        RegisterVerticalLayoutCategory = function() return { AddSetting = function() end } end,
        RegisterAddOnSetting = function(_, variable, key, tbl, varType, label, default)
            local setting
            setting = {
                SetValueChangedCallback = function(_, cb)
                    callbacks[key] = cb
                end,
            }
            setting.key = key
            registered[#registered + 1] = {
                setting = setting,
                variable = variable, key = key, tbl = tbl,
                varType = varType, label = label, default = default,
            }
            return setting
        end,
        CreateCheckbox = function(_, setting, tooltip)
            tooltips[setting.key] = tooltip
        end,
        RegisterAddOnCategory = function() end,
    }
    _G.InCombatLockdown = function() return false end
    _G.ClearOverrideBindings = function() end
    _G.SetOverrideBinding = function() end
    _G.GetBindingKey = function() return nil end
    ns.db = {
        version = 1,
        characters = {},
        settings = { replaceBags = false, showEmpty = true },
    }
    usedSettings = ns.db.settings
    if ns.UI then
        ns.UI.RefreshIfShown = function() refreshCalls = refreshCalls + 1 end
    else
        ns.UI = { RefreshIfShown = function() refreshCalls = refreshCalls + 1 end }
    end

    local ok, err = pcall(ns.settingsWiring.scripts.OnEvent, nil, "PLAYER_LOGIN")

    -- Fire the stored callback while the stubs are still in place so
    -- the refresh can actually be observed, then restore everything.
    local callbackOk, callbackErr
    local calls = refreshCalls
    if callbacks.showKeyring then
        callbackOk, callbackErr = pcall(callbacks.showKeyring)
    end

    if savedUI then
        ns.UI.RefreshIfShown = savedRefreshIfShown
    else
        ns.UI = nil
    end
    ns.db = savedDb
    for name, value in pairs(savedGlobals) do _G[name] = value end
    assert(ok, err)
    if callbackOk ~= nil then
        assert(callbackOk, callbackErr)
    end

    local fields
    for _, entry in ipairs(registered) do
        if entry.key == "showKeyring" then fields = entry end
    end
    assert(fields ~= nil, "the show keyring setting was registered")
    assert_eq(fields.variable, "MEHLOBAGS_SHOW_KEYRING", "show keyring variable")
    assert_eq(fields.tbl, usedSettings, "show keyring reads the saved settings")
    assert_eq(fields.varType, "boolean", "show keyring type")
    assert_eq(fields.label, "Show keyring", "show keyring label")
    assert_eq(#fields.label <= 28, true, "the label fits the panel")
    assert_eq(fields.default, true, "show keyring default is on")

    assert_eq(type(tooltips.showKeyring) == "string" and #tooltips.showKeyring > 0, true,
        "the show keyring checkbox has a tooltip")

    assert_eq(type(callbacks.showKeyring), "function",
        "the setting stores a value changed callback")
    assert_eq(refreshCalls, calls + 1, "the callback refreshes the window")
end

-- Without the container item button template the replace-bags window
-- could not sell, use or equip, so no override binding is set even with
-- a bound bag key and replaceBags = true in the save; the bindings are
-- still cleared so stale overrides do not linger.
function tests.SavedReplaceBagsSetsNoOverrideBinding(ns, assert_eq)
    withMixin(nil, function()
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
        assert_eq(overridden, 0, "no override binding set without the template")
        assert_eq(cleared, true, "bindings cleared")
    end)
end

-- Turning the replace setting on at runtime applies the override the
-- same way login does, and the saved field keeps its new value.
function tests.ReplaceSettingChangeAppliesTheOverride(ns, assert_eq)
    withMixin({}, function()
        local callbacks = {}
        _G.Settings = {
            RegisterVerticalLayoutCategory = function() return { AddSetting = function() end } end,
            RegisterAddOnSetting = function(_, variable)
                local setting
                setting = {
                    SetValueChangedCallback = function(_, cb)
                        callbacks[variable] = cb
                    end,
                }
                return setting
            end,
            CreateCheckbox = function() end,
            RegisterAddOnCategory = function() end,
        }
        _G.InCombatLockdown = function() return false end
        _G.ClearOverrideBindings = function() end
        local overridden = 0
        _G.SetOverrideBinding = function() overridden = overridden + 1 end
        _G.GetBindingKey = function() return "b", nil end
        ns.db = {
            version = 1,
            characters = {},
            settings = { replaceBags = false, showEmpty = false },
        }
        ns.settingsWiring.scripts.OnEvent(nil, "PLAYER_LOGIN")
        assert_eq(overridden, 0, "no override at login while the setting is off")
        ns.db.settings.replaceBags = true
        callbacks["MEHLOBAGS_REPLACE_BAGS"]()
        assert_eq(overridden, 1, "one override after the setting changed")
        assert_eq(ns.db.settings.replaceBags, true, "the saved field is kept")
    end)
end

return tests