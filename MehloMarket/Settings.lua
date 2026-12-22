local _, ns = ...

local Market = ns.Market

local Settings = {}
ns.Settings = Settings

local VAR_TYPE_BOOLEAN = "boolean"

-- One checkbox per tooltip line, in the order the lines appear. Setting
-- variables carry the addon prefix: the settings system needs them
-- unique across every addon. The window label is the same line's name
-- in the addon's own window.
Settings.CHECKBOXES = {
    { key = "vendor", variable = "MEHLOMARKET_SHOW_VENDOR", label = "Show vendor price",
      window = "Vendor price",
      tooltip = "Adds the vendor sell price. Off by default because the game already shows its own sell price." },
    { key = "buyout", variable = "MEHLOMARKET_SHOW_BUYOUT", label = "Show lowest buyout",
      window = "Lowest buyout",
      tooltip = "Adds the lowest buyout seen at the auction house, with how old it is and how many are listed." },
    { key = "market", variable = "MEHLOMARKET_SHOW_MARKET", label = "Show market value",
      window = "Market value",
      tooltip = "Adds the market value: the median of the daily lowest buyouts, with the number of days it rests on." },
    { key = "disenchant", variable = "MEHLOMARKET_SHOW_DISENCHANT", label = "Show disenchant estimate",
      window = "Disenchant estimate",
      tooltip = "Adds the expected disenchant value when a character you play has Enchanting." },
    { key = "advice", variable = "MEHLOMARKET_SHOW_ADVICE", label = "Show advice line",
      window = "Advice: vendor, auction or disenchant",
      tooltip = "Adds one line saying whether to sell to a vendor, auction it or disenchant it." },
    { key = "keep", variable = "MEHLOMARKET_SHOW_KEEP", label = "Suggest sending items needed",
      window = "Which of your characters needs it",
      tooltip = "When one of your characters can use an item to level a profession, the advice line says who to send it to. Needs Mehlo Skills to know what your characters can craft." },
}

-- Key -> the object RegisterAddOnSetting returned, so the window can
-- set a line without rebuilding the category.
Settings.settingObjects = {}

local function currentDB()
    if not ns.db then
        ns.db = Market.EnsureDB(_G.MehloMarketDB)
        _G.MehloMarketDB = ns.db
    end
    return ns.db
end

-- Read Keep.Snapshot(MehloSkillsDB) and GetBuildInfo, run PanelNotes,
-- return the note lines or nil on error.
local function computeNotes()
    local ok, notes = pcall(function()
        local snapshot = ns.Keep.Snapshot(_G.MehloSkillsDB)
        local clientVersion
        if type(_G.GetBuildInfo) == "function" then
            clientVersion = _G.GetBuildInfo()
        end
        return Settings.PanelNotes(snapshot, clientVersion)
    end)
    if ok then
        return notes
    end
    return nil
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
    local category, layout = api.RegisterVerticalLayoutCategory("Mehlo Market")
    Settings.category = category
    for _, box in ipairs(Settings.CHECKBOXES) do
        local setting = api.RegisterAddOnSetting(category, box.variable, box.key,
            db.settings, VAR_TYPE_BOOLEAN, box.label, Market.LINE_DEFAULTS[box.key])
        if setting then
            Settings.settingObjects[box.key] = setting
            api.CreateCheckbox(category, setting, box.tooltip)
        end
    end
    -- Add extra notes lines as grey header initializers when the layout
    -- supports them.  Notes are computed by PanelNotes; when not yet
    -- computed the list is nil.
    if type(layout) == "table" and type(layout.AddInitializer) == "function"
        and type(_G.CreateSettingsListSectionHeaderInitializer) == "function" then
        local notes = computeNotes()
        if type(notes) == "table" then
            for _, note in ipairs(notes) do
                local ok, _ = pcall(function()
                    layout:AddInitializer(
                        _G.CreateSettingsListSectionHeaderInitializer(note))
                end)
                if not ok then
                    -- skip silently
                end
            end
        end
    end
    api.RegisterAddOnCategory(category)
    return category
end

-- Set one line from the window: the settings system's own setter keeps
-- the Options page in step, and the saved value mirrors it for tests.
function Settings.SetLine(key, value)
    value = value and true or false
    local db = currentDB()
    local setting = Settings.settingObjects[key]
    if setting and type(setting.SetValue) == "function" then
        pcall(setting.SetValue, setting, value)
    end
    if db.settings[key] ~= value then
        db.settings[key] = value
    end
end

-- The window reads (and seeds) the same database the panel uses.
Settings.CurrentDB = currentDB

-- Panel notes: the status line then optionally a build mismatch line.
-- Uses the module-level ns for Keep.Status and Paths.build.
function Settings.PanelNotes(snapshot, clientVersion)
    local lines = {}
    if type(ns.Keep) == "table" and type(ns.Keep.Status) == "function" then
        lines[#lines + 1] = ns.Keep.Status(snapshot)
    end
    local build = ns.Paths and ns.Paths.build
    if type(build) == "string" and type(clientVersion) == "string"
        and build ~= clientVersion then
        lines[#lines + 1] = "Leveling data is for build " .. build
    end
    return lines
end

-- The minimap compartment menu's tooltip lines: the addon's name as
-- the title, then the current status, then optional extra notes (grey).
-- Pure, so tests can read it directly.
function Settings.CompartmentLines(db, now, notes)
    local lines = {
        { text = "Mehlo Market", r = 1, g = 0.82, b = 0 },
        { text = Market.StatusText(db, now), r = 0.6, g = 0.6, b = 0.6 },
    }
    if type(notes) == "table" then
        for _, note in ipairs(notes) do
            lines[#lines + 1] = { text = note, r = 0.6, g = 0.6, b = 0.6 }
        end
    end
    return lines
end

-- Minimap addon compartment menu, named by the .toc metadata. The
-- click only toggles the addon's own window; it has no protected
-- parts, so no combat check is needed.
function _G.MehloMarket_OnCompartmentClick()
    if ns.Window and ns.Window.Toggle then
        ns.Window.Toggle()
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
    local notes = computeNotes()
    local lines = Settings.CompartmentLines(currentDB(), now, notes)
    tooltip:SetOwner(button, "ANCHOR_LEFT")
    tooltip:SetText(lines[1].text)
    for lineIndex = 2, #lines do
        local line = lines[lineIndex]
        tooltip:AddLine(line.text, line.r, line.g, line.b, true)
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

-- Slash command: an empty message (or none) toggles the window;
-- /mehlomarket paths audits the leveling data.
if type(_G.SlashCmdList) == "table" then
    _G.SLASH_MEHLOMARKET1 = "/mehlomarket"
    _G.SlashCmdList["MEHLOMARKET"] = function(msg)
        local text = type(msg) == "string" and msg or ""
        text = string.lower((text:gsub("^%s*(.-)%s*$", "%1")))
        if text == "paths" then
            local ok, problems = pcall(ns.Keep.Audit, ns.Paths,
                function(id)
                    local val = _G.C_Item.GetItemInfoInstant(id)
                    return val
                end,
                function(id)
                    local val = _G.C_Item.GetItemInfo(id)
                    return val
                end)
            if not ok then
                print("Mehlo Market paths: audit errored")
                return
            end
            if type(problems) ~= "table" or #problems == 0 then
                print("Mehlo Market paths: all ids resolve")
            else
                print("Mehlo Market paths: " .. #problems .. " problems")
                for _, problem in ipairs(problems) do
                    print(problem)
                end
            end
        else
            if text == "" then
                if ns.Window and ns.Window.Toggle then
                    ns.Window.Toggle()
                end
            else
                print("Mehlo Market: /mehlomarket opens the window, /mehlomarket paths checks the leveling data")
            end
        end
    end
end
