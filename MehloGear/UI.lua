local _, ns = ...

local Gear = ns.Gear

local UI = {}
ns.UI = UI

local ADDON_NAME = "MehloGear"
local FRAME_NAME = "MehloGearFrame"

local FRAME_WIDTH = 420
-- 20px taller than the plain template: the character header line under
-- the window title takes the Inset's top row.
local FRAME_HEIGHT = 470
-- One line per equipped slot inside the scroll, top down.
local ROW_HEIGHT = 16
-- Tabs hang below the frame's bottom edge like Blizzard's Character window
-- tabs; each carries a small class icon left of its label.
local TAB_ICON_SIZE = 14
local TAB_ICON_GAP = 2
local TAB_TEXT_INSET = 6
-- Padding handed to PanelTemplates_TabResize: the shifted label insets
-- (icon side plus the right inset) with slack for the outlined font.
local TAB_RESIZE_PADDING = TAB_TEXT_INSET + TAB_ICON_SIZE + TAB_ICON_GAP + TAB_TEXT_INSET + 4
-- Gap chained between neighbouring tabs inside one tab row.
local TAB_GAP = 1
-- How far one tab row may run: the chain starts 11px inside the frame's
-- left edge and stops the same distance short of the right edge.
local TAB_ROW_MAX_WIDTH = FRAME_WIDTH - 22

-- Header line under the window title: the level follows this separator.
local HEADER_SEPARATOR = "  ·  "

-- Slot names in character-sheet order, head 1 through tabard 19; the
-- window lists whatever is saved in exactly this order, empty slots
-- left out. Both rings and both trinkets share their name.
local SLOT_NAMES = {
    "Head", "Neck", "Shoulder", "Shirt", "Chest", "Waist", "Legs", "Feet",
    "Wrist", "Hands", "Finger", "Finger", "Trinket", "Trinket", "Back",
    "Main Hand", "Off Hand", "Ranged", "Tabard",
}
local MAX_SLOT = #SLOT_NAMES

local LAST_SEEN_FORMAT = "%Y-%m-%d %H:%M"

-- Pure helpers, shared with the tests.

-- The character's full name: first name plus surname when one is stored.
function UI.DisplayName(record)
    if type(record) ~= "table" or type(record.name) ~= "string" then
        return "Unknown"
    end
    if type(record.surname) == "string" and record.surname ~= "" then
        return record.name .. " " .. record.surname
    end
    return record.name
end

-- One slot row: the slot name, the item link text and the item level,
-- or "ilvl ?" while the level is not known yet. An entry without an
-- item id lists nothing, and a missing link falls back to the id.
function UI.RowText(slotName, entry)
    if type(slotName) ~= "string" or type(entry) ~= "table"
        or type(entry.itemID) ~= "number" then
        return nil
    end
    local link = type(entry.link) == "string" and entry.link ~= ""
        and entry.link or tostring(entry.itemID)
    local level = type(entry.itemLevel) == "number"
        and entry.itemLevel or "?"
    return slotName .. ": " .. link .. " (ilvl " .. level .. ")"
end

-- Average item level over the slots that have a known level, rounded
-- to one decimal; nil when none are known yet.
function UI.AverageItemLevel(record)
    local slots = type(record) == "table" and type(record.slots) == "table"
        and record.slots or nil
    if not slots then
        return nil
    end
    local total, count = 0, 0
    for slot = 1, MAX_SLOT do
        local entry = slots[slot]
        if type(entry) == "table" and type(entry.itemLevel) == "number" then
            total = total + entry.itemLevel
            count = count + 1
        end
    end
    if count == 0 then
        return nil
    end
    return math.floor((total / count) * 10 + 0.5) / 10
end

-- The empty state message for the content area: nil when the
-- selected character has saved slots, "Log in on a character to
-- record its gear." when no character is saved, and "Equip
-- something on this character to record it." when a character
-- has no saved slots. The entry argument is the whole entry from
-- UI.Characters, or nil when there are no saved characters.
function UI.EmptyMessage(entry)
    if not entry then
        return "Log in on a character to record its gear."
    end
    local slots = type(entry.record) == "table" and type(entry.record.slots) == "table"
        and entry.record.slots or nil
    if slots then
        for slot = 1, MAX_SLOT do
            local slotEntry = slots[slot]
            if type(slotEntry) == "table" and type(slotEntry.itemID) == "number" then
                return nil
            end
        end
    end
    return "Equip something on this character to record it."
end

-- The line under the window title, the same rules as MehloBags'
-- header line: known parts joined, missing parts left out, nothing
-- known means an empty line. Here the level follows the character's
-- display name, and level 0 counts as not read yet.
function UI.HeaderText(record)
    if type(record) ~= "table" then
        return ""
    end
    local text = UI.DisplayName(record)
    if type(record.level) == "number" and record.level > 0 then
        text = text .. HEADER_SEPARATOR .. "Level " .. record.level
    end
    return text
end

-- Text for the last seen stamp: "now" for the logged-in character,
-- "never" for one without a stamp, the formatted stamp otherwise.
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

-- One entry per saved character, in display name order.
function UI.Characters(db)
    local list = {}
    local characters = type(db) == "table" and type(db.characters) == "table"
        and db.characters or nil
    if characters then
        for guid, record in pairs(characters) do
            list[#list + 1] = { guid = guid, record = record }
        end
    end
    table.sort(list, function(a, b)
        return UI.DisplayName(a.record) < UI.DisplayName(b.record)
    end)
    return list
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
local rowsFrame
local emptyText
local headerText
local averageText
local rows = {}
local tabs = {}
local tabGuids = {}
local tabRecords = {}

local selectedGuid
local selectedEntry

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

-- The window reads the db Data.lua repairs; the scanner keeps filling
-- it while playing. When the window opens first, run the same repair.
local function currentDB()
    if not ns.db then
        ns.db = Gear.EnsureDB(_G.MehloGearDB)
        _G.MehloGearDB = ns.db
    end
    return ns.db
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
            tab:SetPoint("TOPLEFT", tabs[slot - 1], "TOPRIGHT", 1, 0)
        end
        -- The label fontstring from the template; older clients name it
        -- "<tabName>Text" instead of the Text parent key.
        local text = tab.Text
        if not text then
            local name = tab:GetName()
            if type(name) == "string" then
                text = _G[name .. "Text"]
            end
        end
        -- Class icon left of the label; the text slides right to clear it.
        local icon = tab:CreateTexture(nil, "OVERLAY")
        icon:SetSize(TAB_ICON_SIZE, TAB_ICON_SIZE)
        if text then
            icon:SetPoint("RIGHT", text, "LEFT", -TAB_ICON_GAP, 0)
            text:ClearAllPoints()
            text:SetPoint("LEFT", tab, "LEFT", TAB_TEXT_INSET + TAB_ICON_SIZE + TAB_ICON_GAP, 0)
            text:SetPoint("RIGHT", tab, "RIGHT", -TAB_TEXT_INSET, 0)
        else
            icon:SetPoint("LEFT", tab, "LEFT", TAB_TEXT_INSET, 0)
        end
        tab.icon = icon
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
    local characters = UI.Characters(ns.db)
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
        local atlasName = GetClassAtlas
            and GetClassAtlas(entry.record.class or "UNKNOWN") or nil
        local icon = tab.icon
        if icon then
            if atlasName and icon.SetAtlas then
                icon:SetAtlas(atlasName)
                icon:Show()
            else
                icon:Hide()
            end
        end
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

-- The header line under the window title names who the window is
-- looking at; the portrait shows their class icon, set on every
-- refresh. Everything is guarded: the atlas lookup and the template's
-- portrait texture can be missing.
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

-- One line per filled slot in character-sheet order; the pooled
-- fontstrings past the last filled slot are blanked. When no
-- character is saved or the selected character has no saved slots
-- the empty message shows instead of the rows.
local function refreshRows()
    local record = selectedEntry and selectedEntry.record or nil
    local message = UI.EmptyMessage(selectedEntry)
    if message then
        emptyText:SetText(message)
        emptyText:Show()
        rowsFrame:Hide()
        for index = 1, #rows do
            rows[index]:SetText("")
        end
        rowsFrame:SetSize(FRAME_WIDTH - 32, ROW_HEIGHT)
    else
        emptyText:Hide()
        rowsFrame:Show()
        local nextRow = 0
        for slot = 1, MAX_SLOT do
            local entry = record and type(record.slots) == "table"
                and record.slots[slot] or nil
            if type(entry) == "table" and type(entry.itemID) == "number" then
                nextRow = nextRow + 1
                rows[nextRow]:SetText(UI.RowText(SLOT_NAMES[slot], entry))
            end
        end
        for index = nextRow + 1, #rows do
            rows[index]:SetText("")
        end
        rowsFrame:SetSize(FRAME_WIDTH - 32, math.max(nextRow, 1) * ROW_HEIGHT)
    end
end

-- The footer shows the average item level of the slots with a known
-- level, or nothing while none are known.
local function refreshFooter()
    local record = selectedEntry and selectedEntry.record or nil
    local average = UI.AverageItemLevel(record)
    if average then
        averageText:SetText("Average item level " .. string.format("%.1f", average))
    else
        averageText:SetText("")
    end
end

function UI.Refresh()
    if not frame or not frame:IsShown() or not ns.db then
        return
    end
    refreshTabs()
    refreshHeader()
    refreshRows()
    refreshFooter()
end

local function buildFrame()
    if not CreateFrame or not _G.UISpecialFrames then
        return
    end

    frame = CreateFrame("Frame", FRAME_NAME, UIParent, "ButtonFrameTemplate")
    frame:SetSize(FRAME_WIDTH, FRAME_HEIGHT)
    frame:SetPoint("CENTER")
    frame:SetTitle("Mehlo Gear")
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

    frame:SetScript("OnShow", function()
        UI.Refresh()
    end)

    -- The Inset holds everything below the title: the character header
    -- line on its top row, the slot rows underneath, and the footer
    -- above the bottom edge, where the character tabs hang outside the
    -- frame like Blizzard's.
    local inset = frame.Inset

    -- The character header line takes the top of the Inset, under the
    -- window title; the slot rows start below it.
    headerText = inset:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    headerText:SetPoint("TOP", inset, "TOP", 0, -8)

    -- Empty state message, shown when no character is saved or the
    -- selected character has no saved slots; hidden when there are
    -- slots to list.
    emptyText = inset:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    emptyText:SetPoint("TOP", inset, "TOP", 0, -32)
    emptyText:Hide()

    local scroll = CreateFrame("ScrollFrame", FRAME_NAME .. "Scroll", inset, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", inset, "TOPLEFT", 8, -28)
    scroll:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", -8, 30)
    rowsFrame = CreateFrame("Frame", FRAME_NAME .. "Rows", scroll)
    scroll:SetScrollChild(rowsFrame)

    -- One pooled line per slot number: head 1 at the top, tabard 19
    -- below it, blanks where nothing is worn.
    rows = {}
    for index = 1, MAX_SLOT do
        local row = rowsFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row:SetText("")
        row:SetPoint("TOPLEFT", rowsFrame, "TOPLEFT", 4, -((index - 1) * ROW_HEIGHT))
        rows[index] = row
    end

    -- The footer sits clear of the frame's bottom edge, where the tab
    -- anchors bite a couple of pixels into the frame.
    averageText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    averageText:SetText("")
    averageText:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 16, 34)

    MehloGearFrame = frame
end

function UI.Toggle()
    if not frame then
        buildFrame()
    end
    if not frame then
        return
    end
    currentDB()
    if frame:IsShown() then
        frame:Hide()
    else
        frame:Show()
    end
end

-- Slash command and the addon compartment entry; nothing opens on its
-- own and no key binding is needed.
SLASH_MEHLOGEAR1 = "/mgear"
SlashCmdList.MEHLOGEAR = UI.Toggle
MehloGear_Toggle = UI.Toggle
MehloGear_OnCompartmentClick = MehloGear_Toggle
