local _, ns = ...

local Market = ns.Market

local Settings = {}
ns.Settings = Settings

local VAR_TYPE_BOOLEAN = "boolean"

-- One checkbox per tooltip line, in the order the lines appear. Setting
-- variables carry the addon prefix: the settings system needs them
-- unique across every addon.
Settings.CHECKBOXES = {
    { key = "vendor", variable = "MEHLOMARKET_SHOW_VENDOR", label = "Show vendor price",
      tooltip = "Adds the vendor sell price. Off by default because the game already shows its own sell price." },
    { key = "buyout", variable = "MEHLOMARKET_SHOW_BUYOUT", label = "Show lowest buyout",
      tooltip = "Adds the lowest buyout seen at the auction house, with how old it is and how many are listed." },
    { key = "market", variable = "MEHLOMARKET_SHOW_MARKET", label = "Show market value",
      tooltip = "Adds the market value: the median of the daily lowest buyouts, with the number of days it rests on." },
    { key = "disenchant", variable = "MEHLOMARKET_SHOW_DISENCHANT", label = "Show disenchant estimate",
      tooltip = "Adds the expected disenchant value when a character you play has Enchanting." },
    { key = "advice", variable = "MEHLOMARKET_SHOW_ADVICE", label = "Show advice line",
      tooltip = "Adds one line saying whether to sell to a vendor, auction it or disenchant it." },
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

local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_LOGIN")
frame:SetScript("OnEvent", handleEvent)
