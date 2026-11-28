local _, ns = ...

local Gear = ns.Gear

local UI = {}
ns.UI = UI

local ADDON_NAME = "MehloGear"
local FRAME_NAME = "MehloGearFrame"

local FRAME_WIDTH = 420 + 170  -- 590: grown by SIDEBAR_WIDTH for the character column.
local SIDEBAR_WIDTH = 170
-- 20px taller than the plain template: the character header line under
-- the window title takes the Inset's top row.
local FRAME_HEIGHT = 470
-- One line per equipped slot inside the scroll, top down.
local ROW_HEIGHT = 16
-- Sidebar row height for the character list on the left.
local SIDEBAR_ROW_HEIGHT = 30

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

-- Name and surname parts of a character record's display name.
-- Returns "Unknown" for a missing name, nil for a missing or empty surname.
function UI.SidebarRowText(record)
    if type(record) ~= "table" or type(record.name) ~= "string" then
        return "Unknown", nil
    end
    local surname
    if type(record.surname) == "string" and record.surname ~= "" then
        surname = record.surname
    end
    return record.name, surname
end

-- Row top offset inside the scroll child: offset grows negative as the
-- index increases because the scroll frame's content is anchored at the
-- top-left and scrolls downward.
function UI.SidebarRowOffset(index, rowHeight)
    return -(index - 1) * rowHeight
end

-- Scroll offset that puts row `index` in view given the view height and
-- the current scroll offset. 0 shows the first row; the offset grows as
-- the view moves down.
function UI.SidebarScrollFor(index, rowHeight, viewHeight, current)
    local top = (index - 1) * rowHeight
    local bottom = top + rowHeight
    if top < current then
        return top
    end
    if bottom > current + viewHeight then
        return math.max(bottom - viewHeight, 0)
    end
    return current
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
local inset
local rowsFrame
local emptyText
local headerText
local averageText
local rows = {}
local sidebarScroll
local sidebarChild
local sidebarRows = {}
local sidebarRowGuids = {}
local sidebarRowRecords = {}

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

local function ensureSidebarRows(count)
    for index = #sidebarRows + 1, count do
        local slot = index

        local row = CreateFrame("Button", FRAME_NAME .. "SidebarRow" .. index, sidebarChild)
        row:SetHeight(SIDEBAR_ROW_HEIGHT)
        -- Full width of the scroll child, stacked top down.
        if slot == 1 then
            row:SetPoint("TOPLEFT", sidebarChild, "TOPLEFT", 0, 0)
            row:SetPoint("TOPRIGHT", sidebarChild, "TOPRIGHT", 0, 0)
        else
            row:SetPoint("TOPLEFT", sidebarRows[slot - 1], "BOTTOMLEFT", 0, 0)
            row:SetPoint("TOPRIGHT", sidebarRows[slot - 1], "BOTTOMRIGHT", 0, 0)
        end

        -- Class icon, 18x18, 4px from the row's left edge, vertically centred.
        local icon = row:CreateTexture(nil, "OVERLAY")
        icon:SetSize(18, 18)
        icon:SetPoint("LEFT", row, "LEFT", 4, 0)
        row.icon = icon

        -- Name line in class color, GameFontNormal.
        local nameLine = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        nameLine:SetJustifyH("LEFT")
        nameLine:SetWordWrap(false)
        if nameLine.SetMaxLines then
            nameLine:SetMaxLines(1)
        end
        row.nameLine = nameLine

        -- Surname line under the name line, GameFontHighlightSmall.
        local surnameLine = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        surnameLine:SetJustifyH("LEFT")
        surnameLine:SetWordWrap(false)
        if surnameLine.SetMaxLines then
            surnameLine:SetMaxLines(1)
        end
        row.surnameLine = surnameLine

        -- Highlight on selection: stays on when selected.
        local highlight = row:CreateTexture(nil, "BACKGROUND")
        highlight:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
        highlight:SetBlendMode("ADD")
        highlight:SetAllPoints(row)
        highlight:Hide()
        row.highlight = highlight

        -- Hover highlight.
        row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")

        row:SetScript("OnClick", function()
            local guid = sidebarRowGuids[slot]
            if guid then
                selectedGuid = guid
                UI.Refresh()
            end
        end)

        row:SetScript("OnEnter", function()
            local tooltip = _G.GameTooltip
            local record = sidebarRowRecords[slot]
            if not tooltip or not record then
                return
            end
            local name = UI.DisplayName(record)
            local color = C_ClassColor and C_ClassColor.GetClassColor
                and C_ClassColor.GetClassColor(record.class or "UNKNOWN")
            if color and color.WrapTextInColorCode then
                name = color:WrapTextInColorCode(name)
            end
            tooltip:SetOwner(row, "ANCHOR_RIGHT")
            tooltip:AddLine(name)
            local isCurrent = sidebarRowGuids[slot] ~= nil and sidebarRowGuids[slot] == currentGuid()
            tooltip:AddLine("Last seen: " .. UI.LastSeenText(record, isCurrent, date))
            tooltip:Show()
        end)
        row:SetScript("OnLeave", hideTooltip)

        sidebarRows[index] = row
    end
end

local function refreshSidebar()
    local characters = UI.Characters(ns.db)
    ensureSidebarRows(#characters)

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

    local rowRightOffset = 4  -- 4px from the row's right edge

    for index, entry in ipairs(characters) do
        local row = sidebarRows[index]
        local record = entry.record
        local name, surname = UI.SidebarRowText(record)
        local color = C_ClassColor and C_ClassColor.GetClassColor
            and C_ClassColor.GetClassColor(record.class or "UNKNOWN")

        -- Name line text and color.
        local nameLine = row.nameLine
        nameLine:SetText(name)
        if color and color.r and color.g and color.b then
            nameLine:SetTextColor(color.r, color.g, color.b)
        else
            nameLine:SetTextColor(1, 1, 1)
        end

        -- Surname line text.
        local surnameLine = row.surnameLine
        if surname then
            surnameLine:SetText(surname)
        else
            surnameLine:SetText("")
        end

        -- Class icon: atlas when available, hidden otherwise.
        local atlasName = GetClassAtlas
            and GetClassAtlas(record.class or "UNKNOWN") or nil
        local icon = row.icon
        if icon then
            if atlasName and icon.SetAtlas then
                icon:SetAtlas(atlasName)
                icon:Show()
            else
                icon:Hide()
            end
        end

        -- Position the name and surname lines.
        -- Always start 4px right of the icon and end 4px short of the row's
        -- right edge. Both left and right anchored so truncation works.
        -- 4px icon left + 18px icon + 4px gap when icon is shown, else 4px left padding.
        local nameLeft = icon:IsShown() and 26 or 4

        nameLine:ClearAllPoints()
        surnameLine:ClearAllPoints()

        if surname then
            -- Name in the row's top half, surname under it, both inside
            -- the row: offsets run from the row's top edge.
            nameLine:SetPoint("TOPLEFT", row, "TOPLEFT", nameLeft, -3)
            nameLine:SetPoint("TOPRIGHT", row, "TOPRIGHT", -rowRightOffset, -3)
            surnameLine:SetPoint("TOPLEFT", row, "TOPLEFT", nameLeft, -17)
            surnameLine:SetPoint("TOPRIGHT", row, "TOPRIGHT", -rowRightOffset, -17)
            surnameLine:Show()
        else
            -- No surname: name vertically centred.
            nameLine:SetPoint("LEFT", row, "LEFT", nameLeft, 0)
            nameLine:SetPoint("RIGHT", row, "RIGHT", -rowRightOffset, 0)
            surnameLine:Hide()
        end

        -- Selection highlight.
        local isSelected = (selectedIndex == index)
        row.highlight:SetShown(isSelected)

        row:Show()
        sidebarRowGuids[index] = entry.guid
        sidebarRowRecords[index] = record
    end

    -- Hide rows past the character count and clear their stored data.
    for index = #characters + 1, #sidebarRows do
        sidebarRows[index]:Hide()
        sidebarRowGuids[index] = nil
        sidebarRowRecords[index] = nil
    end

    -- Set the scroll child height.
    sidebarChild:SetSize(1, #characters * SIDEBAR_ROW_HEIGHT)

    -- A refresh never scrolls: the ScrollFrame keeps its own offset, so a
    -- click or a wheel scroll stays put. OnShow scrolls to the selected row.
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
    -- The content area width matches the old frame's interior: use the
    -- Inset's current width, not the grown frame width.
    local contentWidth = numericGetter(inset, "GetWidth")
    if not contentWidth then
        contentWidth = 420 - 32  -- Fallback: the old FRAME_WIDTH - 32.
    end
    local rowsWidth = contentWidth - 16  -- 8px margin on each side.

    if message then
        emptyText:SetText(message)
        emptyText:Show()
        rowsFrame:Hide()
        for index = 1, #rows do
            rows[index]:SetText("")
        end
        rowsFrame:SetSize(rowsWidth, ROW_HEIGHT)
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
        rowsFrame:SetSize(rowsWidth, math.max(nextRow, 1) * ROW_HEIGHT)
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
    refreshSidebar()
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
        -- Scroll the sidebar so the selected row is in view.
        if sidebarScroll and selectedEntry then
            local characters = UI.Characters(ns.db)
            for index, entry in ipairs(characters) do
                if entry.guid == selectedGuid then
                    local viewHeight = numericGetter(sidebarScroll, "GetHeight")
                        or 100
                    if type(viewHeight) == "number" and viewHeight > 0 then
                        local current = numericGetter(sidebarScroll, "GetVerticalScroll") or 0
                        local off = UI.SidebarScrollFor(index, SIDEBAR_ROW_HEIGHT, viewHeight, current)
                        sidebarScroll:SetVerticalScroll(off)
                    end
                    break
                end
            end
        end
    end)

    -- The Inset holds everything below the title: the character header
    -- line on its top row, the slot rows underneath, and the footer
    -- above the bottom edge.
    inset = frame.Inset

    -- Move the Inset right by SIDEBAR_WIDTH: preserve all existing anchors
    -- but increase the left x offset by SIDEBAR_WIDTH. Never use
    -- ClearAllPoints on the Inset (it removes the template's bottom-right
    -- anchor too).
    local numPoints = inset:GetNumPoints()
    local points = {}
    for i = 1, numPoints do
        local point, relativeTo, relativePoint, x, y = inset:GetPoint(i)
        -- Only left-side anchors move; the right edge stays where the
        -- template put it, so the Inset keeps its width.
        if type(x) == "number" and type(point) == "string" and point:find("LEFT", 1, true) then
            x = x + SIDEBAR_WIDTH
        end
        points[i] = { point, relativeTo, relativePoint, x, y }
    end
    -- Clear and reset all anchors with the adjusted left offsets.
    inset:ClearAllPoints()
    for i = 1, #points do
        local p = points[i]
        inset:SetPoint(p[1], p[2], p[3], p[4], p[5])
    end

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

    -- The footer sits above the frame's bottom edge.
    averageText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    averageText:SetText("")
    averageText:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 16 + SIDEBAR_WIDTH, 34)

    -- Sidebar: a scroll frame on the frame's left side, from under the
    -- portrait (64px from top) to the bottom inner edge (8px from bottom).
    -- The scrollbar sits 22px inside the column's right edge.
    sidebarScroll = CreateFrame("ScrollFrame", FRAME_NAME .. "SidebarScroll", frame, "UIPanelScrollFrameTemplate")
    sidebarScroll:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -64)
    sidebarScroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMLEFT", SIDEBAR_WIDTH - 22, 8)

    sidebarChild = CreateFrame("Frame", FRAME_NAME .. "SidebarChild", sidebarScroll)
    sidebarScroll:SetScrollChild(sidebarChild)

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
