local _, ns = ...

local Gear = ns.Gear

local Settings = {}
ns.Settings = Settings

-- One checkbox per gear setting, in a fixed order. Setting variables
-- carry the addon prefix: the settings system needs them unique across
-- every addon.
Settings.CHECKBOXES = {
    {
        key = "enchantMark",
        variable = "MEHLOGEAR_SHOW_ENCHANT_MARK",
        label = "Mark missing enchants",
        tooltip = "Draws a small gold corner mark on a slot that can be enchanted but is not, "
            .. "and adds a No enchant line to that slot's tooltip.",
    },
    {
        key = "tooltipLine",
        variable = "MEHLOGEAR_SHOW_UPGRADE_LINE",
        label = "Show upgrade tooltip line",
        tooltip = "Adds a Mehlo line to item tooltips that says whether the item "
            .. "is an upgrade for this character.",
    },
}

local function currentDB()
    if not ns.db then
        ns.db = Gear.EnsureDB(_G.MehloGearDB)
        _G.MehloGearDB = ns.db
    end
    return ns.db
end

-- Build the Settings API category. Guarded so loading without the API
-- (tests) is a no-op. The checkboxes write straight into db.settings,
-- which the tooltip and UI read on every hover.
function Settings.RegisterCategory()
    local api = _G.Settings
    if not (api and api.RegisterVerticalLayoutCategory) then
        return nil
    end
    local db = currentDB()
    local category = api.RegisterVerticalLayoutCategory("Mehlo Gear")
    for _, box in ipairs(Settings.CHECKBOXES) do
        local setting = api.RegisterAddOnSetting(category, box.variable, box.key,
            db.settings, "boolean", box.label, Gear.SETTING_DEFAULTS[box.key])
        if setting then
            api.CreateCheckbox(category, setting, box.tooltip)
        end
    end
    api.RegisterAddOnCategory(category)
    return category
end

local function handleEvent(_, event)
    if event == "PLAYER_LOGIN" then
        Settings.RegisterCategory()
    end
end

-- An addon-owned frame registers the category once the client is up.
if _G.CreateFrame then
    local frame = CreateFrame("Frame")
    frame:RegisterEvent("PLAYER_LOGIN")
    frame:SetScript("OnEvent", handleEvent)
end
