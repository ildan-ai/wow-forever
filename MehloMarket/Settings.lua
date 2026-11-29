local _, ns = ...

local Market = ns.Market

local Settings = {}
ns.Settings = Settings

local VAR_TYPE_BOOLEAN = "boolean"

-- One checkbox per tooltip line, in the order the lines appear. Setting
-- variables carry the addon prefix: the settings system needs them
-- unique across every addon.
Settings.CHECKBOXES = {
    { key = "vendor", variable = "MEHLOMARKET_SHOW_VENDOR", label = "Show the vendor price (the game shows its own sell price)" },
    { key = "buyout", variable = "MEHLOMARKET_SHOW_BUYOUT", label = "Show the lowest buyout" },
    { key = "market", variable = "MEHLOMARKET_SHOW_MARKET", label = "Show the market value" },
    { key = "disenchant", variable = "MEHLOMARKET_SHOW_DISENCHANT", label = "Show the disenchant estimate" },
    { key = "advice", variable = "MEHLOMARKET_SHOW_ADVICE", label = "Show the sell, auction or disenchant advice" },
}

local function currentDB()
    if not ns.db then
        ns.db = Market.EnsureDB(_G.MehloMarketDB)
        _G.MehloMarketDB = ns.db
    end
    return ns.db
end

-- Build the Settings API category. Guarded so loading without the API
-- (tests) is a no-op. The checkboxes write straight into db.settings,
-- which the tooltip reads on every hover.
function Settings.RegisterCategory()
    local api = _G.Settings
    if not (api and api.RegisterVerticalLayoutCategory) then
        return nil
    end
    local db = currentDB()
    local category = api.RegisterVerticalLayoutCategory("Mehlo Market")
    for _, box in ipairs(Settings.CHECKBOXES) do
        local setting = api.RegisterAddOnSetting(category, box.variable, box.key,
            db.settings, VAR_TYPE_BOOLEAN, box.label, Market.LINE_DEFAULTS[box.key])
        if setting then
            api.CreateCheckbox(category, setting, nil)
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

local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_LOGIN")
frame:SetScript("OnEvent", handleEvent)
