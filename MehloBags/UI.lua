local _, ns = ...

local Data = ns.Data

local UI = {}
ns.UI = UI

local ADDON_NAME = "MehloBags"
local FRAME_NAME = "MehloBagsFrame"

local FRAME_WIDTH = 560
local FRAME_HEIGHT = 520
local PER_ROW = 8
local BUTTON_SIZE = 37

local VIEWS = { "Bags", "Bank", "Mail" }
local VIEW_LISTS = { Bags = "bagItems", Bank = "bankItems", Mail = "mailItems" }

local BANK_MESSAGE = "Visit the bank on this character to record it."
local MAIL_MESSAGE = "Open the mailbox on this character to record it."
local LAST_SEEN_FORMAT = "%Y-%m-%d %H:%M"
local REFRESH_THROTTLE = 0.2

-- Pure helpers, shared with the tests.

-- Offsets of a grid slot: index 1 sits at the top left, rows run downwards.
function UI.GridPosition(index, perRow, size)
    perRow = perRow or PER_ROW
    size = size or BUTTON_SIZE
    local row = math.floor((index - 1) / perRow)
    local column = (index - 1) % perRow
    return column * size, -row * size
end

-- Message for a view whose source was never read; nil once items can show.
function UI.EmptyMessage(view, record)
    if view == "Bank" and not (record and record.bankSeen) then
        return BANK_MESSAGE
    end
    if view == "Mail" and not (record and record.mailSeen) then
        return MAIL_MESSAGE
    end
    return nil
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

-- Item name for Data.Search: prefer the client's cached name, fall back to
-- the bracketed text in the link so search works before an item is cached.
local function nameOf(itemID, link)
    local name = C_Item.GetItemInfo(link or itemID)
    if name then
        return name
    end
    if link then
        return string.match(link, "%[(.-)%]")
    end
    return nil
end

-- Widget handles; everything is built by buildFrame on the first Toggle, so
-- loading this file never touches the client and tests can stub freely.
local frame
local grid
local searchBox
local emptyText
local moneyFrame
local accountLabel
local accountMoneyFrame
local lastSeenText
local tabs = {}
local tabGuids = {}
local itemButtons = {}

local selectedGuid
local selectedEntry
local selectedView = "Bags"
local searchText = ""
local refreshScheduled = false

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

local function clearSearch()
    searchText = ""
    if searchBox then
        searchBox:SetText("")
    end
end

-- One grid entry per item ID; the first link seen supplies the tooltip.
local function collectViewItems(record, view)
    local entries = record and record[VIEW_LISTS[view]] or nil
    local byID = {}
    local items = {}
    if type(entries) == "table" then
        for index = 1, #entries do
            local entry = entries[index]
            local itemID = entry and entry.itemID
            local count = entry and entry.count or 0
            if type(itemID) == "number" and count > 0 then
                local item = byID[itemID]
                if not item then
                    item = { itemID = itemID, count = 0, link = nil }
                    byID[itemID] = item
                    items[#items + 1] = item
                end
                item.count = item.count + count
                if not item.link and entry.link then
                    item.link = entry.link
                end
            end
        end
    end
    return items
end

local function itemOnEnter(button)
    local tooltip = _G.GameTooltip
    if not tooltip or not button.itemID then
        return
    end
    local link = button.link
    tooltip:SetOwner(button, "ANCHOR_RIGHT")
    if link and (string.find(link, "|H", 1, true) or string.find(link, "|c", 1, true)) then
        tooltip:SetHyperlink(link)
    else
        tooltip:SetItemByID(button.itemID)
    end
    if button.tooltipLine then
        tooltip:AddLine(button.tooltipLine)
    end
    tooltip:Show()
end

local function itemOnLeave()
    if _G.GameTooltip then
        _G.GameTooltip:Hide()
    end
end

-- The pool grows on demand; buttons past the current list are hidden, not freed.
local function acquireItemButton(index)
    local button = itemButtons[index]
    if not button then
        button = CreateFrame("ItemButton", nil, grid)
        button:SetSize(BUTTON_SIZE, BUTTON_SIZE)
        button:SetScript("OnEnter", itemOnEnter)
        button:SetScript("OnLeave", itemOnLeave)
        itemButtons[index] = button
    end
    return button
end

-- Rebuild the button pool from a list of { itemID, count, link } entries.
local function showItemButtons(entries)
    for index = 1, #entries do
        local button = acquireItemButton(index)
        local entry = entries[index]
        local _, _, _, _, icon = C_Item.GetItemInfoInstant(entry.itemID)
        local _, link, quality = C_Item.GetItemInfo(entry.link or entry.itemID)
        SetItemButtonTexture(button, icon)
        SetItemButtonCount(button, entry.count or 1)
        if quality then
            SetItemButtonQuality(button, quality, entry.link or link)
        end
        if not entry.link and link then
            entry.link = link
        end
        button.itemID = entry.itemID
        button.link = entry.link
        button.tooltipLine = entry.tooltipLine
        local x, y = UI.GridPosition(index, PER_ROW, BUTTON_SIZE)
        button:ClearAllPoints()
        button:SetPoint("TOPLEFT", grid, "TOPLEFT", x, y)
        button:Show()
    end
    for index = #entries + 1, #itemButtons do
        local button = itemButtons[index]
        button.itemID = nil
        button.link = nil
        button.tooltipLine = nil
        button:Hide()
    end
    local rows = math.ceil(math.max(#entries, 1) / PER_ROW)
    grid:SetSize(PER_ROW * BUTTON_SIZE, rows * BUTTON_SIZE)
end

local function ensureTabs(count)
    for index = #tabs + 1, count do
        local tab = CreateFrame("Button", FRAME_NAME .. "Tab" .. index, frame, "PanelTabButtonTemplate")
        local slot = index
        if slot == 1 then
            tab:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 16, 4)
        else
            tab:SetPoint("BOTTOMLEFT", tabs[slot - 1], "BOTTOMRIGHT", 0, 0)
        end
        tab:SetScript("OnClick", function()
            local guid = tabGuids[slot]
            if guid then
                selectedGuid = guid
                clearSearch()
                UI.Refresh()
            end
        end)
        tabs[index] = tab
    end
end

local function refreshTabs()
    local characters = Data.Characters(ns.db)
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
        local name = Data.DisplayName(entry.record)
        local color = C_ClassColor.GetClassColor(entry.record.class or "UNKNOWN")
        if color then
            name = color:WrapTextInColorCode(name)
        end
        tabs[index]:SetText(name)
        optionalCall(PanelTemplates_TabResize, tabs[index])
        tabs[index]:Show()
        tabGuids[index] = entry.guid
    end
    for index = #characters + 1, #tabs do
        tabs[index]:Hide()
        tabGuids[index] = nil
    end

    optionalCall(PanelTemplates_SetNumTabs, frame, #characters)
    if selectedIndex then
        optionalCall(PanelTemplates_SetTab, frame, selectedIndex)
    end
end

local function refreshFooter()
    local record = selectedEntry and selectedEntry.record or nil
    MoneyFrame_Update(moneyFrame, (record and record.money) or 0)
    MoneyFrame_Update(accountMoneyFrame, Data.TotalMoney(ns.db))
    local isCurrent = selectedEntry ~= nil and selectedEntry.guid == currentGuid()
    lastSeenText:SetText("Last seen: " .. UI.LastSeenText(record, isCurrent, date))
end

local function refreshGrid()
    if searchText ~= "" then
        local results = Data.Search(ns.db, searchText, nameOf)
        local entries = {}
        for index = 1, #results do
            local result = results[index]
            entries[#entries + 1] = {
                itemID = result.itemID,
                count = result.count,
                link = result.link,
                tooltipLine = result.name .. " (" .. result.where .. ")",
            }
        end
        emptyText:SetText("")
        showItemButtons(entries)
        return
    end

    local record = selectedEntry and selectedEntry.record or nil
    emptyText:SetText(UI.EmptyMessage(selectedView, record) or "")
    showItemButtons(collectViewItems(record, selectedView))
end

function UI.Refresh()
    if not frame or not frame:IsShown() or not ns.db then
        return
    end
    refreshTabs()
    refreshFooter()
    refreshGrid()
end

-- Safe entry point for Scan.lua: refresh only when the window exists and is
-- on screen, so scan events before the first Toggle stay no-ops.
function UI.RefreshIfShown()
    if frame and frame:IsShown() then
        UI.Refresh()
    end
end

local function scheduleRefresh()
    if refreshScheduled then
        return
    end
    refreshScheduled = true
    C_Timer.After(REFRESH_THROTTLE, function()
        refreshScheduled = false
        UI.Refresh()
    end)
end

local function buildFrame()
    if not CreateFrame or not _G.UISpecialFrames then
        return
    end

    frame = CreateFrame("Frame", FRAME_NAME, UIParent, "ButtonFrameTemplate")
    frame:SetSize(FRAME_WIDTH, FRAME_HEIGHT)
    frame:SetPoint("CENTER")
    frame:SetTitle("Mehlo Bags")
    optionalCall(ButtonFrameTemplate_HidePortrait, frame)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:SetClampedToScreen(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    frame:Hide()
    table.insert(_G.UISpecialFrames, FRAME_NAME)

    frame:SetScript("OnShow", function()
        if ns.Scan and ns.Scan.RefreshCurrent then
            ns.Scan.RefreshCurrent()
        end
        UI.Refresh()
    end)
    frame:SetScript("OnEvent", function(self, event)
        if event == "GET_ITEM_INFO_RECEIVED" and self:IsShown() then
            scheduleRefresh()
        end
    end)
    frame:RegisterEvent("GET_ITEM_INFO_RECEIVED")

    -- The Inset holds everything below the title: view buttons and search on
    -- a header row, the grid underneath, the footer between it and the tabs.
    local inset = frame.Inset

    local previousViewButton
    for index, view in ipairs(VIEWS) do
        local button = CreateFrame("Button", FRAME_NAME .. view, frame, "UIPanelButtonTemplate")
        button:SetSize(70, 22)
        button:SetText(view)
        if index == 1 then
            button:SetPoint("TOPLEFT", inset, "TOPLEFT", 8, -8)
        else
            button:SetPoint("TOPLEFT", previousViewButton, "TOPRIGHT", 8, 0)
        end
        button:SetScript("OnClick", function()
            selectedView = view
            UI.Refresh()
        end)
        previousViewButton = button
    end

    searchBox = CreateFrame("EditBox", FRAME_NAME .. "Search", frame, "SearchBoxTemplate")
    searchBox:SetSize(160, 22)
    searchBox:SetPoint("TOPRIGHT", inset, "TOPRIGHT", -8, -8)
    searchBox:SetAutoFocus(false)
    searchBox:SetScript("OnTextChanged", function(self)
        if SearchBoxTemplate_OnTextChanged then
            SearchBoxTemplate_OnTextChanged(self)
        end
        searchText = self:GetText() or ""
        UI.Refresh()
    end)

    local scroll = CreateFrame("ScrollFrame", FRAME_NAME .. "Scroll", inset, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", inset, "TOPLEFT", 8, -36)
    scroll:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", -8, 30)
    grid = CreateFrame("Frame", FRAME_NAME .. "Grid", scroll)
    scroll:SetScrollChild(grid)

    emptyText = inset:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    emptyText:SetPoint("CENTER")

    moneyFrame = CreateFrame("Frame", FRAME_NAME .. "Money", frame, "SmallMoneyFrameTemplate")
    moneyFrame:ClearAllPoints()
    moneyFrame:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 16, 42)
    accountLabel = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    accountLabel:SetText("Account: ")
    accountLabel:SetPoint("BOTTOMLEFT", moneyFrame, "BOTTOMRIGHT", 10, 2)
    accountMoneyFrame = CreateFrame("Frame", FRAME_NAME .. "AccountMoney", frame, "SmallMoneyFrameTemplate")
    accountMoneyFrame:ClearAllPoints()
    accountMoneyFrame:SetPoint("BOTTOMLEFT", accountLabel, "BOTTOMRIGHT", 0, -2)

    lastSeenText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    lastSeenText:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -16, 44)

    MehloBagsFrame = frame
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

-- Slash command, key binding header and the addon compartment entry.
SLASH_MEHLOBAGS1 = "/mbags"
SlashCmdList.MEHLOBAGS = UI.Toggle
BINDING_HEADER_MEHLOBAGS = "Mehlo Bags"
BINDING_NAME_MEHLOBAGS_TOGGLE = "Toggle Mehlo Bags"
MehloBags_Toggle = UI.Toggle
MehloBags_OnCompartmentClick = MehloBags_Toggle
