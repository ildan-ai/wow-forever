local _, ns = ...

local Skills = ns.Skills

local UI = {}
ns.SkillsUI = UI

local ADDON_NAME = "MehloSkills"
local FRAME_NAME = "MehloSkillsFrame"

local FRAME_WIDTH = 560
local FRAME_HEIGHT = 420
-- The spell and trainer lists are text rows: one line each, section
-- titles taking the same height so the rows stack without gaps.
local LINE_HEIGHT = 16
-- The Inset sits inside the template's border and the scroll keeps an
-- 8px margin each side, so the scroll child is that much narrower.
local LIST_WIDTH = FRAME_WIDTH - 48
-- Header line under the window title: the same rule Mehlo Bags uses,
-- the zone follows this separator.
local HEADER_SEPARATOR = "  ·  "
-- Two spaces between the parts of one row, so name, level and cost
-- read as columns.
local ROW_SEPARATOR = "  "
local TAB_TEXT_INSET = 6
-- Padding handed to PanelTemplates_TabResize: the label insets on both
-- sides with slack for the outlined font.
local TAB_RESIZE_PADDING = TAB_TEXT_INSET + TAB_TEXT_INSET + 4
-- Gap chained between neighbouring tabs inside one tab row.
local TAB_GAP = 1
-- How far one tab row may run: the chain starts 11px inside the frame's
-- left edge and stops the same distance short of the right edge.
local TAB_ROW_MAX_WIDTH = FRAME_WIDTH - 22

local VIEWS = { "Spells", "Trainer", "Professions" }
-- Sections stacked inside the Trainer view, in display order.
local SECTION_TITLES = { "Can learn now", "Coming up" }
local TRAINER_MESSAGE = "Visit your class trainer on this character to record it."
local PROFESSIONS_MESSAGE = "Open a profession window on this character to record it."
local SPELLS_MESSAGE = "Open your spellbook on this character to record it."
-- Lines a visited trainer's empty sections show instead of nothing.
local LEARNABLE_MESSAGE = "Nothing to learn right now."
local UPCOMING_MESSAGE = "Nothing more from this trainer yet."
local LAST_SEEN_FORMAT = "%Y-%m-%d %H:%M"

-- Pure helpers, shared with the tests.

-- The line under the window title, the way Blizzard's Character window
-- names who you are looking at: "Level <level> <race> <className>", then
-- "  ·  <zone>" when a zone is stored. Missing parts are left out; with
-- only the class known the stored class name stands alone, and with
-- nothing known the line is empty.
function UI.HeaderText(record)
    if type(record) ~= "table" then
        return ""
    end
    local parts = {}
    if type(record.level) == "number" then
        parts[#parts + 1] = "Level " .. record.level
    end
    if type(record.race) == "string" and record.race ~= "" then
        parts[#parts + 1] = record.race
    end
    if type(record.className) == "string" and record.className ~= "" then
        parts[#parts + 1] = record.className
    end
    local text = table.concat(parts, " ")
    if text ~= "" and type(record.zone) == "string" and record.zone ~= "" then
        text = text .. HEADER_SEPARATOR .. record.zone
    end
    return text
end

-- Full display name: first name plus surname when there is one.
function UI.DisplayName(record)
    if type(record) ~= "table" or type(record.name) ~= "string" then
        return "Unknown"
    end
    if type(record.surname) == "string" and record.surname ~= "" then
        return record.name .. " " .. record.surname
    end
    return record.name
end

function UI.LastSeenText(record, isCurrent, dateFn)
    if isCurrent then
        return "now"
    end
    local lastSeen = (type(record) == "table" and record.lastSeen) or 0
    if lastSeen == 0 then
        return "never"
    end
    return dateFn(LAST_SEEN_FORMAT, lastSeen)
end

-- Pure money text: whole copper split into gold, silver and copper.
-- Gold keeps a zero silver ("2g 0s 3c"), plain silver drops a zero
-- copper, so a trainer cost always reads the same way.
function UI.MoneyText(copper)
    if type(copper) ~= "number" then
        return nil
    end
    local gold = math.floor(copper / 10000)
    local silver = math.floor((copper % 10000) / 100)
    local coins = copper % 100
    if gold > 0 then
        return gold .. "g " .. silver .. "s " .. coins .. "c"
    end
    if silver > 0 then
        if coins > 0 then
            return silver .. "s " .. coins .. "c"
        end
        return silver .. "s"
    end
    return coins .. "c"
end

-- One trainer row: "Polymorph Rank 2  level 20  42s". The name and rank
-- line read first, then the required level and the cost; a part the
-- snapshot does not store is left out. A service without a string name
-- has no row, so callers can skip it.
function UI.TrainerRowText(service)
    if type(service) ~= "table" or type(service.name) ~= "string" or service.name == "" then
        return nil
    end
    local head = service.name
    if type(service.subText) == "string" and service.subText ~= "" then
        head = head .. " " .. service.subText
    end
    local parts = {}
    if head ~= "" then
        parts[#parts + 1] = head
    end
    if type(service.level) == "number" then
        parts[#parts + 1] = "level " .. service.level
    end
    local cost = UI.MoneyText(service.cost)
    if cost then
        parts[#parts + 1] = cost
    end
    return table.concat(parts, ROW_SEPARATOR)
end

-- One profession row: "Tailoring  150/225  recipes 2/3", the recipe
-- counts from Skills.RecipeCounts. A profession without a skill level
-- yet leaves the rank slot out; the recipe counts always show.
function UI.ProfessionRowText(name, profession)
    local parts = {}
    if type(name) == "string" and name ~= "" then
        parts[#parts + 1] = name
    end
    if type(profession) == "table" and type(profession.skill) == "number"
        and type(profession.max) == "number" then
        parts[#parts + 1] = profession.skill .. "/" .. profession.max
    end
    local known, total = Skills.RecipeCounts(profession)
    parts[#parts + 1] = "recipes " .. known .. "/" .. total
    return table.concat(parts, ROW_SEPARATOR)
end

-- Saved spell names, alphabetical for the Spells list; nameless entries
-- are skipped the way a repair left them.
function UI.SortedSpellNames(record)
    local names = {}
    local spells = type(record) == "table" and record.spells or nil
    if type(spells) == "table" then
        for index = 1, #spells do
            local entry = spells[index]
            local name = type(entry) == "table" and entry.name or nil
            if type(name) == "string" and name ~= "" then
                names[#names + 1] = name
            end
        end
    end
    table.sort(names)
    return names
end

-- Message for the Spells view when no spell name was saved; nil once
-- one is.
function UI.SpellsEmptyMessage(record)
    if #UI.SortedSpellNames(record) == 0 then
        return SPELLS_MESSAGE
    end
    return nil
end

-- Saved profession names, alphabetical for the Professions list; a key
-- that is not a string, or a value that is not a table, is skipped the
-- way a repair left them.
function UI.SortedProfessionNames(record)
    local names = {}
    local professions = type(record) == "table" and record.professions or nil
    if type(professions) == "table" then
        for name, profession in pairs(professions) do
            if type(name) == "string" and type(profession) == "table" then
                names[#names + 1] = name
            end
        end
    end
    table.sort(names)
    return names
end

-- Message for the Trainer view when this character never visited the
-- trainer; nil once a visit was recorded, visited or not.
function UI.TrainerEmptyMessage(record)
    local trainer = type(record) == "table" and record.trainer or nil
    if not (type(trainer) == "table" and type(trainer.seen) == "number"
        and trainer.seen > 0) then
        return TRAINER_MESSAGE
    end
    return nil
end

-- Message for one section of a visited Trainer view when its rows came
-- out empty: the section title picks the line. nil once the section has
-- a row to show.
function UI.TrainerSectionMessage(title, rowCount)
    if rowCount > 0 then
        return nil
    end
    if title == SECTION_TITLES[1] then
        return LEARNABLE_MESSAGE
    end
    return UPCOMING_MESSAGE
end

-- Message for the Professions view when nothing was recorded yet.
function UI.ProfessionsEmptyMessage(record)
    if #UI.SortedProfessionNames(record) == 0 then
        return PROFESSIONS_MESSAGE
    end
    return nil
end

-- Row wrapping for the character tabs: widths lists each tab's width in
-- order and maxWidth bounds how far one row may run. Returns, for each
-- tab, its { row, x, width }: row starts at 1, x is the tab's left offset
-- inside its row with gap chained between neighbours, and width is the
-- tab's applied width, clamped down to maxWidth when the tab measured
-- wider so callers can shrink it and let the label truncate inside. A
-- tab wraps to the next row when it would end past maxWidth, and a
-- single tab wider than maxWidth sits alone on its row.
function UI.TabRows(widths, maxWidth, gap)
    gap = gap or TAB_GAP
    local placements = {}
    local row, x = 1, 0
    for index = 1, #widths do
        local width = widths[index] or 0
        local clamped = math.min(width, maxWidth)
        if x > 0 and x + width > maxWidth then
            row = row + 1
            x = 0
        end
        placements[index] = { row = row, x = x, width = clamped }
        x = x + clamped + gap
    end
    return placements
end

-- Numeric getter guard: real frames answer GetWidth/GetHeight with
-- numbers, fake frames answer with themselves, so anything but a number
-- means "no measurement" and callers keep their existing anchors.
local function numericGetter(obj, method)
    local getter = obj[method]
    if type(getter) ~= "function" then
        return nil
    end
    local value = getter(obj)
    if type(value) == "number" then
        return value
    end
    return nil
end

-- Widget handles; everything is built by buildFrame on the first Toggle, so
-- loading this file never touches the client and tests can stub freely.
local frame
local list
local headerText
local tabs = {}
local tabGuids = {}
local tabRecords = {}
-- The scroll child's text rows: one pool per style, so a reused line
-- keeps its font.
local titleLines = {}
local rowLines = {}

local selectedGuid
local selectedEntry
-- Spells stays the default: it is what every character always has,
-- while the trainer and profession lists depend on visits.
local selectedView = "Spells"

-- Template helpers exist only in the client; skip them under fake frames.
local function optionalCall(fn, ...)
    if fn then
        return fn(...)
    end
    return nil
end

local function currentGuid()
    return UnitGUID and UnitGUID("player") or nil
end

local function hideTooltip()
    if _G.GameTooltip then
        _G.GameTooltip:Hide()
    end
end

-- One entry per saved character, sorted by display name so the same
-- save always lists the same way.
local function characterList()
    local characters = {}
    local source = type(ns.db) == "table" and ns.db.characters or nil
    if type(source) == "table" then
        for guid, record in pairs(source) do
            if type(record) == "table" then
                characters[#characters + 1] = { guid = guid, record = record }
            end
        end
    end
    table.sort(characters, function(a, b)
        return UI.DisplayName(a.record) < UI.DisplayName(b.record)
    end)
    return characters
end

-- The current view's text rows: titles carry title = true. A view whose
-- source was never read, or which holds nothing to list, shows its
-- placeholder line instead.
local function viewEntries(record)
    if selectedView == "Trainer" then
        local message = UI.TrainerEmptyMessage(record)
        if message then
            return { { text = message } }
        end
        local sections = {
            { title = SECTION_TITLES[1], services = Skills.Learnable(record) },
            { title = SECTION_TITLES[2], services = Skills.Upcoming(record) },
        }
        local entries = {}
        for index = 1, #sections do
            local section = sections[index]
            entries[#entries + 1] = { text = section.title, title = true }
            local rows = 0
            for serviceIndex = 1, #section.services do
                local text = UI.TrainerRowText(section.services[serviceIndex])
                if text then
                    rows = rows + 1
                    entries[#entries + 1] = { text = text }
                end
            end
            local emptyMessage = UI.TrainerSectionMessage(section.title, rows)
            if emptyMessage then
                entries[#entries + 1] = { text = emptyMessage }
            end
        end
        return entries
    end
    if selectedView == "Professions" then
        local message = UI.ProfessionsEmptyMessage(record)
        if message then
            return { { text = message } }
        end
        -- Professions are keyed by name; sorted names keep the list stable.
        local professions = record.professions
        local names = UI.SortedProfessionNames(record)
        local entries = {}
        for index = 1, #names do
            local name = names[index]
            entries[index] = {
                text = UI.ProfessionRowText(name, professions[name]),
            }
        end
        return entries
    end
    -- Spells: one row per saved spell name, alphabetical.
    local message = UI.SpellsEmptyMessage(record)
    if message then
        return { { text = message } }
    end
    local entries = {}
    local names = UI.SortedSpellNames(record)
    for index = 1, #names do
        entries[index] = { text = names[index] }
    end
    return entries
end

-- Current view key; the view buttons change it.
function UI.SelectView(view)
    selectedView = view
    UI.Refresh()
end

function UI.SelectedView()
    return selectedView
end

local function ensureTabs(count)
    for index = #tabs + 1, count do
        local tab = CreateFrame("Button", FRAME_NAME .. "Tab" .. index, frame, "PanelTabButtonTemplate")
        local slot = index
        -- Blizzard's Character window tabs hang below the frame's bottom
        -- edge: the first tab sits on the frame's bottom left corner, the
        -- rest chain off the previous tab. refreshTabs re-anchors the
        -- chain into rows once the real tab widths are known.
        if slot == 1 then
            tab:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", 11, 2)
        else
            tab:SetPoint("TOPLEFT", tabs[slot - 1], "TOPRIGHT", TAB_GAP, 0)
        end
        tab:SetScript("OnClick", function()
            local guid = tabGuids[slot]
            if guid then
                selectedGuid = guid
                UI.Refresh()
            end
        end)
        -- Hovering a tab: the full display name in the class color and the
        -- last seen stamp under it.
        tab:SetScript("OnEnter", function()
            local tooltip = _G.GameTooltip
            local record = tabRecords[slot]
            if not tooltip or not record then
                return
            end
            local name = UI.DisplayName(record)
            local color = C_ClassColor and C_ClassColor.GetClassColor
                and C_ClassColor.GetClassColor(record.class or "UNKNOWN")
            if color and color.WrapTextInColorCode then
                name = color:WrapTextInColorCode(name)
            end
            tooltip:SetOwner(tab, "ANCHOR_RIGHT")
            tooltip:AddLine(name)
            local isCurrent = tabGuids[slot] ~= nil and tabGuids[slot] == currentGuid()
            tooltip:AddLine("Last seen: " .. UI.LastSeenText(record, isCurrent, date))
            tooltip:Show()
        end)
        tab:SetScript("OnLeave", hideTooltip)
        tabs[index] = tab
    end
end

local function refreshTabs()
    local characters = characterList()
    ensureTabs(#characters)

    -- Default to the current character, then to the first one listed.
    local selectedIndex
    for index, entry in ipairs(characters) do
        if entry.guid == selectedGuid then
            selectedIndex = index
        end
    end
    if not selectedIndex then
        local guid = currentGuid()
        for index, entry in ipairs(characters) do
            if entry.guid == guid then
                selectedIndex = index
                break
            end
        end
    end
    if not selectedIndex and #characters > 0 then
        selectedIndex = 1
    end

    selectedEntry = selectedIndex and characters[selectedIndex] or nil
    if selectedEntry then
        selectedGuid = selectedEntry.guid
    end

    for index, entry in ipairs(characters) do
        local tab = tabs[index]
        -- Template font colors only: the selected tab brightens on its own,
        -- the way Blizzard's tabs do.
        tab:SetText(UI.DisplayName(entry.record))
        -- Arguments: tab, padding, absoluteSize, minWidth, maxWidth.
        optionalCall(PanelTemplates_TabResize, tab, TAB_RESIZE_PADDING, nil, nil, TAB_ROW_MAX_WIDTH)
        tab:Show()
        tabGuids[index] = entry.guid
        tabRecords[index] = entry.record
    end

    -- Wrap the tab chain into rows: each tab's width is read after the
    -- resize, every row starts at the frame's bottom left corner like
    -- the first one does, and each further row hangs a tab height below
    -- the previous one, so the chain never runs past the frame's right
    -- edge no matter how many characters there are. A tab wider than the
    -- row limit is clamped to it and its width applied, so the label
    -- truncates inside the tab instead of running past the frame.
    -- Without numeric sizes (fake frames) the anchors from ensureTabs
    -- stand.
    local widths = {}
    local tabHeight
    local measurable = true
    for index = 1, #characters do
        local tab = tabs[index]
        local width = numericGetter(tab, "GetWidth")
        if width then
            widths[index] = width
        else
            measurable = false
        end
        if not tabHeight then
            tabHeight = numericGetter(tab, "GetHeight")
        end
    end
    if measurable and tabHeight then
        local placements = UI.TabRows(widths, TAB_ROW_MAX_WIDTH, TAB_GAP)
        local row
        for index = 1, #characters do
            local tab = tabs[index]
            local place = placements[index]
            if place.width ~= widths[index] then
                tab:SetWidth(place.width)
            end
            tab:ClearAllPoints()
            if place.row ~= row then
                tab:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", 11, 2 - (place.row - 1) * tabHeight)
                row = place.row
            else
                tab:SetPoint("TOPLEFT", tabs[index - 1], "TOPRIGHT", TAB_GAP, 0)
            end
        end
    end
    for index = #characters + 1, #tabs do
        tabs[index]:Hide()
        tabGuids[index] = nil
        tabRecords[index] = nil
    end

    optionalCall(PanelTemplates_SetNumTabs, frame, #characters)
    if selectedIndex then
        optionalCall(PanelTemplates_SetTab, frame, selectedIndex)
    end
end

-- Title, header line and portrait name who the window is looking at,
-- the way Blizzard's Character window does. Everything is guarded: the
-- atlas lookup and the template's portrait texture can be missing.
local function refreshHeader()
    local record = selectedEntry and selectedEntry.record or nil
    headerText:SetText(UI.HeaderText(record))
    local atlasName = record and GetClassAtlas
        and GetClassAtlas(record.class or "UNKNOWN") or nil
    local portrait = frame.PortraitContainer and frame.PortraitContainer.portrait or nil
    if portrait then
        if atlasName and portrait.SetAtlas then
            portrait:SetAtlas(atlasName)
            portrait:Show()
        else
            portrait:Hide()
        end
    end
end

-- Draw the view's rows into the two pools: titles and rows are separate
-- pools so a reused line keeps its font. Each line anchors at its own
-- offset, one line height below the previous one.
local function drawLines(entries)
    local titleIndex, rowIndex = 0, 0
    local y = 0
    for index = 1, #entries do
        local entry = entries[index]
        local line
        if entry.title then
            titleIndex = titleIndex + 1
            line = titleLines[titleIndex]
            if not line then
                line = list:CreateFontString(nil, "OVERLAY", "GameFontNormal")
                titleLines[titleIndex] = line
            end
        else
            rowIndex = rowIndex + 1
            line = rowLines[rowIndex]
            if not line then
                line = list:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
                rowLines[rowIndex] = line
            end
        end
        line:SetText(entry.text or "")
        line:ClearAllPoints()
        line:SetPoint("TOPLEFT", list, "TOPLEFT", 0, y)
        line:Show()
        y = y - LINE_HEIGHT
    end
    -- Rows past the current list are blanked and hidden, not freed.
    for index = titleIndex + 1, #titleLines do
        titleLines[index]:SetText("")
        titleLines[index]:Hide()
    end
    for index = rowIndex + 1, #rowLines do
        rowLines[index]:SetText("")
        rowLines[index]:Hide()
    end
    return #entries
end

local function refreshList()
    local record = selectedEntry and selectedEntry.record or nil
    local count = drawLines(viewEntries(record))
    list:SetSize(LIST_WIDTH, math.max(count, 1) * LINE_HEIGHT)
end

function UI.Refresh()
    if not frame or not frame:IsShown() or not ns.db then
        return
    end
    refreshTabs()
    refreshHeader()
    refreshList()
end

local function buildFrame()
    if not CreateFrame or not _G.UISpecialFrames then
        return
    end

    frame = CreateFrame("Frame", FRAME_NAME, UIParent, "ButtonFrameTemplate")
    frame:SetSize(FRAME_WIDTH, FRAME_HEIGHT)
    frame:SetPoint("CENTER")
    frame:SetTitle("Mehlo Skills")
    -- The portrait shows the selected character's class icon, set on
    -- every refresh; every template piece is guarded where it is used.
    optionalCall(ButtonFrameTemplate_ShowPortrait, frame)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:SetClampedToScreen(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    frame:Hide()
    table.insert(_G.UISpecialFrames, FRAME_NAME)

    -- Opening the window reads the current character first, so the
    -- spell list is fresh before it draws.
    frame:SetScript("OnShow", function()
        if ns.Scan and ns.Scan.RefreshCurrent then
            ns.Scan.RefreshCurrent()
        end
        UI.Refresh()
    end)

    -- The Inset holds everything below the title: the character header
    -- line on its top row, the view buttons underneath, and the scroll
    -- list below them, where the character tabs hang outside the frame
    -- like Blizzard's.
    local inset = frame.Inset

    -- The character header line takes the top of the Inset, under the
    -- window title; the view buttons row starts below it.
    headerText = inset:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    headerText:SetPoint("TOP", inset, "TOP", 0, -8)

    local previousViewButton
    for index, view in ipairs(VIEWS) do
        local button = CreateFrame("Button", FRAME_NAME .. view, frame, "UIPanelButtonTemplate")
        button:SetSize(100, 22)
        button:SetText(view)
        if index == 1 then
            button:SetPoint("TOPLEFT", inset, "TOPLEFT", 8, -28)
        else
            button:SetPoint("TOPLEFT", previousViewButton, "TOPRIGHT", 8, 0)
        end
        button:SetScript("OnClick", function()
            UI.SelectView(view)
        end)
        previousViewButton = button
    end

    local scroll = CreateFrame("ScrollFrame", FRAME_NAME .. "Scroll", inset, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", inset, "TOPLEFT", 8, -56)
    scroll:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", -8, -8)
    list = CreateFrame("Frame", FRAME_NAME .. "List", scroll)
    scroll:SetScrollChild(list)

    titleLines = {}
    rowLines = {}

    MehloSkillsFrame = frame
end

function UI.Toggle()
    if not frame then
        buildFrame()
    end
    if not frame then
        return
    end
    if frame:IsShown() then
        frame:Hide()
    else
        frame:Show()
    end
end

-- Slash command and the addon compartment entry.
SLASH_MEHLOSKILLS1 = "/mskills"
SlashCmdList.MEHLOSKILLS = UI.Toggle
MehloSkills_Toggle = UI.Toggle
MehloSkills_OnCompartmentClick = MehloSkills_Toggle
