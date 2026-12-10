local _, ns = ...

local Settings = {}
ns.Settings = Settings

local ADDON_NAME = "MehloBags"
local OWNER_NAME = "MehloBagsOverrideFrame"

-- Pure: return unique keys bound to OPENALLBAGS and TOGGLEBACKPACK,
-- in that order, skipping nils. getBindingKey(key) returns the keys
-- bound to an action (up to two).
function Settings.OverrideKeys(getBindingKey)
    local keys = {}
    local seen = {}
    local actions = { "OPENALLBAGS", "TOGGLEBACKPACK" }
    for _, action in ipairs(actions) do
        local key1, key2 = getBindingKey(action)
        if key1 and not seen[key1] then
            seen[key1] = true
            keys[#keys + 1] = key1
        end
        if key2 and not seen[key2] then
            seen[key2] = true
            keys[#keys + 1] = key2
        end
    end
    return keys
end

local overridePending = false
local overrideFrame
local settingsCategory

-- Apply or clear override bindings based on the replaceBags setting.
-- In combat the call is deferred; check InCombatLockdown() first.
local VAR_TYPE_BOOLEAN = "boolean"

local function ApplyOverrides()
    if _G.InCombatLockdown and _G.InCombatLockdown() then
        overridePending = true
        return
    end
    overridePending = false
    if not overrideFrame then
        overrideFrame = _G.CreateFrame and _G.CreateFrame("Frame", OWNER_NAME)
        if not overrideFrame then
            return
        end
    end
    _G.ClearOverrideBindings(overrideFrame)
    local db = ns.db or {}
    local settings = db.settings or {}
    -- Bindings are only overridden while the setting is on and
    -- Blizzard's container item button template exists, because without
    -- it the window could not sell, use or equip; the clear always runs
    -- so stale overrides are removed.
    if settings.replaceBags == true and ns.Secure ~= nil and ns.Secure.Available() then
        local keys = Settings.OverrideKeys(_G.GetBindingKey)
        for _, key in ipairs(keys) do
            _G.SetOverrideBinding(overrideFrame, false, key, "MEHLOBAGS_TOGGLE")
        end
    end
end

-- Schedule the override update; used from event handlers and callbacks.
local function scheduleOverrides()
    local timer = _G.C_Timer
    if timer and timer.After then
        timer.After(0, ApplyOverrides)
    else
        ApplyOverrides()
    end
end

-- Build the Settings API category. Guard every call so loading without
-- the API (tests) is a no-op. Setting variables carry the addon prefix:
-- the settings system needs them unique across every addon.
function Settings.RegisterCategory()
    if not _G.Settings then
        return
    end
    settingsCategory = _G.Settings.RegisterVerticalLayoutCategory("Mehlo Bags")
    local db = ns.db or {}
    if db.settings == nil then
        db.settings = {}
    end

    -- "Replace bags" checkbox.
    local replaceSetting = _G.Settings.RegisterAddOnSetting(settingsCategory, "MEHLOBAGS_REPLACE_BAGS", "replaceBags", db.settings, VAR_TYPE_BOOLEAN, "Open instead of default bags", false)
    if replaceSetting then
        _G.Settings.CreateCheckbox(settingsCategory, replaceSetting, "Your bag keys, the bag bar buttons, and opening a mailbox, vendor, bank or auction house show Mehlo Bags for the character you are playing, where you can sell, use and equip. Other characters stay view only. Hold Shift and click a bag bar button for the default bags.")
        replaceSetting:SetValueChangedCallback(function()
            scheduleOverrides()
            if ns.BlizzardBags ~= nil and ns.BlizzardBags.RefreshBar ~= nil then
                ns.BlizzardBags.RefreshBar()
            end
            if ns.UI and ns.UI.RefreshIfShown then
                ns.UI.RefreshIfShown()
            end
        end)
    end

    -- "Show empty slots" checkbox.
    local emptyKey = "showEmpty"
    local emptySetting = _G.Settings.RegisterAddOnSetting(settingsCategory,
        "MEHLOBAGS_SHOW_EMPTY", emptyKey, db.settings,
        VAR_TYPE_BOOLEAN, "Show empty slots", true)
    if emptySetting then
        _G.Settings.CreateCheckbox(settingsCategory, emptySetting,
            "Draw the empty slots of each bag and bank tab after the items.")
        emptySetting:SetValueChangedCallback(function()
            if ns.UI and ns.UI.RefreshIfShown then
                ns.UI.RefreshIfShown()
            end
        end)
    end

    -- "Show keyring" checkbox.
    local keyringSetting = _G.Settings.RegisterAddOnSetting(settingsCategory,
        "MEHLOBAGS_SHOW_KEYRING", "showKeyring", db.settings,
        VAR_TYPE_BOOLEAN, "Show keyring", true)
    if keyringSetting then
        _G.Settings.CreateCheckbox(settingsCategory, keyringSetting,
            "Show the keyring section in the Bags and All tabs. Keys still count in tooltips.")
        keyringSetting:SetValueChangedCallback(function()
            if ns.UI and ns.UI.RefreshIfShown then
                ns.UI.RefreshIfShown()
            end
        end)
    end

    _G.Settings.RegisterAddOnCategory(settingsCategory)
end

-- Called on PLAYER_LOGIN and UPDATE_BINDINGS to ensure overrides are
-- applied after the saved variables and bindings are loaded.
function Settings.ApplyOnLoad()
    scheduleOverrides()
end

-- Called on PLAYER_REGEN_ENABLED when a combat-deferred override is pending.
function Settings.OnCombatEnd()
    if overridePending then
        ApplyOverrides()
    end
end

-- Event wiring: set up handlers for login, bindings update, and combat end.
local REGISTERED_EVENTS = {
    "PLAYER_LOGIN",
    "UPDATE_BINDINGS",
    "PLAYER_REGEN_ENABLED",
}

local function handleEvent(_, event)
    if event == "PLAYER_LOGIN" then
        Settings.RegisterCategory()
        Settings.ApplyOnLoad()
        return
    end
    if event == "UPDATE_BINDINGS" then
        Settings.ApplyOnLoad()
        return
    end
    if event == "PLAYER_REGEN_ENABLED" then
        Settings.OnCombatEnd()
        return
    end
end

local frame = CreateFrame("Frame")
for index = 1, #REGISTERED_EVENTS do
    frame:RegisterEvent(REGISTERED_EVENTS[index])
end
frame:SetScript("OnEvent", handleEvent)