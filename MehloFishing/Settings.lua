local _, ns = ...

local Settings = {}
ns.Settings = Settings

-- Build the Settings API category. Every call is guarded so loading without
-- the client API (plain LuaJIT) or with no saved database yet is a no-op,
-- and the whole registration runs only once. Setting variables carry the
-- addon prefix: the settings system needs them unique across every addon.
function Settings.Register()
    if not _G.Settings then
        return
    end
    if ns.db == nil then
        return
    end
    if Settings.registered then
        return
    end
    Settings.registered = true

    local category = _G.Settings.RegisterVerticalLayoutCategory("Mehlo Fishing")

    -- "One key" checkbox. The callback feeds the new value straight into
    -- Keys.Evaluate, which applies or restores the game settings at once.
    local oneKeySetting = _G.Settings.RegisterAddOnSetting(category, "MEHLOFISHING_ONE_KEY", "oneKey", ns.db.settings, "boolean", "One key to cast and loot", true)
    if oneKeySetting then
        _G.Settings.CreateCheckbox(category, oneKeySetting, "Set the key in Key Bindings under Mehlo Fishing. Pick a key you use for nothing else.")
        oneKeySetting:SetValueChangedCallback(function()
            ns.Keys.Evaluate()
        end)
    end

    -- "Double right-click" checkbox.
    local doubleClickSetting = _G.Settings.RegisterAddOnSetting(category, "MEHLOFISHING_DOUBLE_CLICK", "doubleClick", ns.db.settings, "boolean", "Double right-click casts Fishing (pole on only)", true)
    if doubleClickSetting then
        _G.Settings.CreateCheckbox(category, doubleClickSetting, "A single right-click is never touched, and a right-click on the bobber stays the game's own. Only a second click on open ground, right after the first, casts Fishing. It never puts the pole on and never loots. There is no automatic recast: after a catch, the next fish key press or double right-click casts.")
        doubleClickSetting:SetValueChangedCallback(function()
            ns.Keys.Evaluate()
        end)
    end

    -- "Louder splash" checkbox.
    local splashSetting = _G.Settings.RegisterAddOnSetting(category, "MEHLOFISHING_SPLASH", "splash", ns.db.settings, "boolean", "Louder splash while fishing", true)
    if splashSetting then
        _G.Settings.CreateCheckbox(category, splashSetting, "Sound effects up, music and ambient sound down. Your own levels come back when the pole comes off.")
        splashSetting:SetValueChangedCallback(function()
            ns.Keys.Evaluate()
        end)
    end

    -- "Show the bar" checkbox.
    local showBarSetting = _G.Settings.RegisterAddOnSetting(category, "MEHLOFISHING_SHOW_BAR", "showBar", ns.db.settings, "boolean", "Show the fishing bar while the pole is on", true)
    if showBarSetting then
        _G.Settings.CreateCheckbox(category, showBarSetting, "Shows the small bar when the pole goes on and hides it when the pole comes off. /mehlofishing opens it any time.")
        showBarSetting:SetValueChangedCallback(function()
            if ns.UI ~= nil and type(ns.UI.RefreshBar) == "function" then
                ns.UI.RefreshBar()
            end
        end)
    end

    _G.Settings.RegisterAddOnCategory(category)
    Settings.category = category
end

-- Open this addon's page in the Settings window, if it exists.
function Settings.Open()
    if _G.Settings and Settings.category and type(_G.Settings.OpenToCategory) == "function" then
        _G.Settings.OpenToCategory(Settings.category:GetID())
    end
end