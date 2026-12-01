local _, ns = ...

local Settings = {}
ns.Settings = Settings

local ADDON_NAME = "MehloSkills"

local VAR_TYPE_BOOLEAN = "boolean"

-- The Settings category; nil when the API is absent.
local settingsCategory

-- Register the settings category and checkbox. Guard every call so
-- loading without the API (tests) is a no-op.
function Settings.RegisterCategory()
    if not _G.Settings then
        return
    end
    settingsCategory = _G.Settings.RegisterVerticalLayoutCategory("Mehlo Skills")
    local db = ns.db or {}
    if db.settings == nil then
        db.settings = {}
    end

    -- Show the priority strip checkbox.
    local showSetting = _G.Settings.RegisterAddOnSetting(settingsCategory,
        "MEHLOSKILLS_SHOW_ROTATION", "showRotation", db.settings,
        VAR_TYPE_BOOLEAN, "Show the priority strip", true)
    if showSetting then
        _G.Settings.CreateCheckbox(settingsCategory, showSetting,
            "Shows what to press for your talent build and level under the spell list. Our own suggestions.")
        showSetting:SetValueChangedCallback(function()
            if ns.SkillsUI and ns.SkillsUI.Refresh then
                ns.SkillsUI.Refresh()
            end
        end)
    end

    _G.Settings.RegisterAddOnCategory(settingsCategory)
end

-- Called on PLAYER_LOGIN to register the category.
function Settings.ApplyOnLoad()
    Settings.RegisterCategory()
end

-- Event wiring: set up handler for PLAYER_LOGIN.
local REGISTERED_EVENTS = {
    "PLAYER_LOGIN",
}

local function handleEvent(_, event)
    if event == "PLAYER_LOGIN" then
        Settings.ApplyOnLoad()
        return
    end
end

local frame = CreateFrame("Frame")
for index = 1, #REGISTERED_EVENTS do
    frame:RegisterEvent(REGISTERED_EVENTS[index])
end
frame:SetScript("OnEvent", handleEvent)