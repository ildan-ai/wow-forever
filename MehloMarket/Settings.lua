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
    { key = "keep", variable = "MEHLOMARKET_SHOW_KEEP", label = "Suggest sending items needed",
      tooltip = "When one of your characters can use an item to level a profession, the advice line says who to send it to. Needs Mehlo Skills to know what your characters can craft." },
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
    -- Keep the category so the compartment click can open this panel.
    Settings.category = category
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

-- The minimap compartment menu's tooltip lines: the addon's name as
-- the title, then the current status. Pure, so tests can read it
-- directly.
function Settings.CompartmentLines(db, now)
    return {
        { text = "Mehlo Market", r = 1, g = 0.82, b = 0 },
        { text = Market.StatusText(db, now), r = 0.6, g = 0.6, b = 0.6 },
    }
end

-- Minimap addon compartment menu, named by the .toc metadata. The
-- click opens the settings panel. In combat nothing is touched at
-- all, and the open runs in a pcall so a Blizzard-side failure never
-- breaks the click.
function _G.MehloMarket_OnCompartmentClick()
    if type(_G.InCombatLockdown) == "function" and _G.InCombatLockdown() then
        return
    end
    if type(Settings.category) ~= "table" or type(Settings.category.GetID) ~= "function" then
        return
    end
    local api = _G.Settings
    if api and type(api.OpenToCategory) == "function" then
        pcall(function() api.OpenToCategory(Settings.category:GetID()) end)
    end
end

function _G.MehloMarket_OnCompartmentEnter(addonName, button)
    local tooltip = _G.GameTooltip
    if not tooltip then
        return
    end
    local now = 0
    if type(_G.time) == "function" then
        now = _G.time()
    end
    local lines = Settings.CompartmentLines(currentDB(), now)
    tooltip:SetOwner(button, "ANCHOR_LEFT")
    tooltip:SetText(lines[1].text)
    for lineIndex = 2, #lines do
        local line = lines[lineIndex]
        tooltip:AddLine(line.text, line.r, line.g, line.b)
    end
    tooltip:Show()
end

function _G.MehloMarket_OnCompartmentLeave()
    if _G.GameTooltip then
        _G.GameTooltip:Hide()
    end
end

local function handleEvent(_, event)
    if event == "PLAYER_LOGIN" then
        Settings.RegisterCategory()
    end
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("PLAYER_LOGIN")
frame:SetScript("OnEvent", handleEvent)
