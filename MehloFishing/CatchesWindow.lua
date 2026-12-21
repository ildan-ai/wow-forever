local _, ns = ...

local Window = {}

-- The body of the catches window before anything has been caught: grey text,
-- centered by the frame code. Two lines joined with one newline, and the
-- footer never shows while the body is empty.
Window.EMPTY_LINES = { "No catches yet.", "Counting starts with your first fish." }

-- The title painted on the template portrait header, matching the bar.
Window.TITLE = "Mehlo Fishing: Catches"

-- Column labels above the price columns of every zone header, so a priced row
-- reads plainly. Kept as constants so the future frame code has one place to
-- copy the words from.
Window.COL_EACH = "each"
Window.COL_TOTAL = "total"

-- Hand back one price lookup for the market addon. When Mehlo Market has not
-- loaded its API there is no price and nil answers; when it exists the call is
-- passed straight through, because callers wrap PriceFn in their own pcall and
-- decide what an error means.
function Window.PriceFn(itemID)
    if type(_G.MehloMarket_BuyPriceFor) == "function" then
        return _G.MehloMarket_BuyPriceFor(itemID)
    end
    return nil
end

-- Turn zone summaries from Catches.Zones into flat line records in display
-- order: one zone header, one row per item, then a summary carrying the zone
-- total. nameOf(itemID) gives the cached item name or nil, and an unknown name
-- falls back to "item " plus the id so the row still says what it is. Money
-- cells go through Data.MoneyText, which answers nil without money, so an
-- unpriced row simply shows an empty column instead of a zero. One fish stays
-- plural, the same rule the rest of the addon uses for counts.
function Window.Lines(zones, nameOf)
    local lines = {}
    if type(zones) ~= "table" or #zones == 0 then
        return lines
    end
    local Data = ns.Data
    for index = 1, #zones do
        local zone = zones[index]
        lines[#lines + 1] = { kind = "zone", text = zone.zone }
        local rows = type(zone.rows) == "table" and zone.rows or {}
        for rowIndex = 1, #rows do
            local row = rows[rowIndex]
            -- An unknown name degrades to "item <id>" rather than hiding the
            -- catch, since the count is known even before the tooltip cache is.
            local name = type(nameOf) == "function" and nameOf(row.itemID) or nil
            if type(name) ~= "string" or name == "" then
                name = "item " .. tostring(row.itemID)
            end
            lines[#lines + 1] = {
                kind = "row",
                text = name .. " x" .. tostring(row.count),
                each = Data.MoneyText(row.unit) or "",
                total = Data.MoneyText(row.total) or "",
            }
        end
        lines[#lines + 1] = {
            kind = "sum",
            text = tostring(zone.fish) .. " fish",
            total = Data.MoneyText(zone.total) or "",
        }
    end
    return lines
end

-- The grey footer under the whole list. No zones means no footer at all, the
-- empty body replaces it. When any zone carries a price the total is valued at
-- the lowest buyout seen, so the age quoted is the oldest priced scan across
-- zones, the weakest link of the value chain; AgeText may still give nothing
-- for a missing timestamp, and then the text admits the age is unknown. With
-- catches but no prices anywhere the footer waits for the first market scan.
function Window.Footer(zones, now)
    if type(zones) ~= "table" or #zones == 0 then
        return nil
    end
    local Data = ns.Data
    local priced = false
    local oldest = nil
    for index = 1, #zones do
        local zone = zones[index]
        if type(zone.total) == "number" then
            priced = true
            if type(zone.oldestSeen) == "number" and (oldest == nil or zone.oldestSeen < oldest) then
                oldest = zone.oldestSeen
            end
        end
    end
    if not priced then
        return "No prices yet. Mehlo Market fills them in after a scan."
    end
    local age = Data.AgeText(now, oldest) or "age unknown"
    return "Valued at the lowest buyout from the last scan (" .. age .. ")."
end

-- The header names the character holding the log. Returns the display name and
-- the part that follows it: " (level)" when the record knows a level, else just
-- " (you)" when this is the player's own character, or nothing at all. You is
-- kept out of the color decision, so the caller can paint the name in class
-- color and leave this part grey.
function Window.Header(record, you)
    local name = ns.Data.DisplayName(record)
    local suffix = ""
    if type(record) == "table" and type(record.level) == "number" then
        suffix = " (" .. record.level .. ")"
    end
    if you then
        suffix = suffix .. " (you)"
    end
    return name, suffix
end

-- Run a template helper only when the client really has one, so the same code
-- loads under plain Lua with fake frames where ButtonFrameTemplate_HidePortrait
-- is missing.
local function optionalCall(fn, ...)
    if type(fn) == "function" then
        return fn(...)
    end
    return nil
end

-- A line on the content frame: three strings parented to it, built on demand
-- for the row that needs them and pooled for every later row, so no string is
-- ever created twice. The left string carries the zone or item text from x 0;
-- each sits right-aligned in its column; total right-aligns in the last one.
local function makeLine(font)
    local widgets = {
        text = Window.content:CreateFontString(nil, "OVERLAY", font),
        each = Window.content:CreateFontString(nil, "OVERLAY", font),
        total = Window.content:CreateFontString(nil, "OVERLAY", font),
    }
    widgets.text:SetPoint("TOPLEFT", Window.content, "TOPLEFT", 0, -8)
    widgets.text:SetWidth(200)
    widgets.text:SetJustifyH("LEFT")
    widgets.each:SetPoint("TOPRIGHT", Window.content, "TOPRIGHT", -145, -8)
    widgets.each:SetWidth(65)
    widgets.each:SetJustifyH("RIGHT")
    widgets.total:SetPoint("TOPRIGHT", Window.content, "TOPRIGHT", -80, -8)
    widgets.total:SetWidth(65)
    widgets.total:SetJustifyH("RIGHT")
    return widgets
end

-- Hand back pool widget index, making one on demand when the list runs short.
local function poolLine(index)
    local pool = Window.pool
    local widgets = pool[index]
    if widgets == nil then
        -- GameFontHighlight everywhere: the money columns read as well as the
        -- names at this size, and one font keeps the columns aligned.
        widgets = makeLine("GameFontHighlight")
        pool[index] = widgets
    end
    return widgets
end

-- Paint the header: the character name in class color when the record knows the
-- class and the client can wrap color codes, the level part grey after it, the
-- whole string dimmed further when nothing was colored (a record without a
-- class still reads plainly).
local function setHeader()
    local guid = (_G.UnitGUID ~= nil and type(_G.UnitGUID) == "function") and _G.UnitGUID("player") or nil
    local record = nil
    if type(guid) == "string" and type(ns.db.characters) == "table" then
        record = ns.db.characters[guid]
    end
    local name, suffix = Window.Header(record, true)
    local class = type(record) == "table" and record.class or nil
    local colored = false
    if type(class) == "string" and _G.C_ClassColor ~= nil and type(_G.C_ClassColor.GetClassColor) == "function" then
        local color = _G.C_ClassColor.GetClassColor(class)
        if color ~= nil and type(color.WrapTextInColorCode) == "function" then
            name = color:WrapTextInColorCode(name)
            colored = true
        end
    end
    local text = name .. suffix
    if not colored then
        -- Wrap the whole line in the bar's grey, since nothing else carried
        -- any color into it.
        text = "|cff9a9a9a" .. text .. "|r"
    end
    Window.header:SetText(text)
end

-- Fill the scroll body from the flat lines, drawing every third kind the way
-- the window promises: gold zone headers with their column labels, normal item
-- rows, and sums whose total is worth the eye drawn above the rest.
local function drawLines(lines)
    local y = 0
    local lastKind = nil
    for index = 1, #lines do
        local line = lines[index]
        -- Six pixels separate a sum from whatever stands before it, enough to
        -- see the break without eating the height of a full row.
        local gap = (line.kind == "sum" and lastKind ~= nil) and 6 or 0
        local widgets = poolLine(index)
        if line.kind == "zone" then
            -- Zone names glow gold like the rest of the addon highlights names,
            -- and the two column labels wear the same gold so the money under
            -- them reads as belonging to this zone.
            widgets.text:SetText("|cffffd100" .. tostring(line.text) .. "|r")
            widgets.each:SetText("|cffffd100" .. Window.COL_EACH .. "|r")
            widgets.total:SetText("|cffffd100" .. Window.COL_TOTAL .. "|r")
        else
            -- Row and sum lines carry no color: Names are plain text and the
            -- MoneyText strings arrive already formatted, so an unpriced cell
            -- is simply empty rather than a zero.
            widgets.text:SetText(tostring(line.text))
            widgets.each:SetText(line.each or "")
            widgets.total:SetText(line.total or "")
        end
        -- The pooled widgets keep their columns; only their height moves down
        -- with the list. Eight pixels sit between rows, half the step on each
        -- side of the baseline.
        widgets.text:ClearAllPoints()
        widgets.text:SetPoint("TOPLEFT", Window.content, "TOPLEFT", 0, -(y + gap + 8))
        widgets.each:ClearAllPoints()
        widgets.each:SetPoint("TOPRIGHT", Window.content, "TOPRIGHT", -70, -(y + gap + 8))
        widgets.total:ClearAllPoints()
        widgets.total:SetPoint("TOPRIGHT", Window.content, "TOPRIGHT", -5, -(y + gap + 8))
        widgets.text:Show()
        widgets.each:Show()
        widgets.total:Show()
        y = y + gap + 16
        lastKind = line.kind
    end
    -- Everything beyond what this list needed stays hidden, the pool reused for
    -- the next refresh instead of growing forever.
    local count = #lines
    for index = count + 1, #Window.pool do
        local widgets = Window.pool[index]
        widgets.text:Hide()
        widgets.each:Hide()
        widgets.total:Hide()
    end
    -- Some breathing room under the last line, so a scrolled list never ends
    -- flush against the bottom edge.
    Window.content:SetHeight(y + 8)
end

-- Build the catches window once, the first time it is asked to show. Nothing
-- runs while this file loads; Show builds and opens it, and Refresh fills it.
-- A second call finds the frame already built and does nothing.
function Window.Build()
    if Window.frame ~= nil then
        return
    end
    -- The scroll child reparents under the frame, which lockdown refuses in
    -- combat, so build nothing until the fight is over; the caller asks again.
    if type(_G.InCombatLockdown) == "function" and _G.InCombatLockdown() == true then
        return
    end
    if type(_G.CreateFrame) ~= "function" or _G.UIParent == nil or type(_G.UISpecialFrames) ~= "table" then
        return
    end

    local frame = _G.CreateFrame("Frame", "MehloFishingCatches", _G.UIParent, "ButtonFrameTemplate")
    optionalCall(_G.ButtonFrameTemplate_HidePortrait, frame)
    if type(frame.SetTitle) == "function" then
        frame:SetTitle(Window.TITLE)
    end
    frame:SetSize(400, 330)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:SetClampedToScreen(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function()
        frame:StartMoving()
    end)
    frame:SetScript("OnDragStop", function()
        frame:StopMovingOrSizing()
    end)

    -- No saved placement: the window always opens near the top center of the
    -- screen, just left of dead center, clear of the chat and map corners.
    frame:SetPoint("CENTER", _G.UIParent, "CENTER", 40, -20)

    -- Escape closes the window: the name joins UISpecialFrames the way the
    -- game keeps its own windows closable by the key.
    table.insert(_G.UISpecialFrames, "MehloFishingCatches")
    frame:Hide()

    -- Reopening always shows the newest state, not a stale one.
    frame:SetScript("OnShow", function()
        Window.Refresh()
    end)

    Window.frame = frame

    -- Row 36: who the log belongs to. The string carries no width and no wrap,
    -- so a long name simply runs on under the title.
    Window.header = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    Window.header:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, -36)

    -- The list itself: a panel scroll frame leaving room for the scrollbar on
    -- the right and the footer below, holding the single content frame every
    -- pooled line anchors to.
    Window.scroll = _G.CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
    Window.scroll:SetPoint("TOPLEFT", frame, "TOPLEFT", 12, -60)
    Window.scroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -30, 40)
    Window.content = _G.CreateFrame("Frame", nil, Window.scroll)
    Window.content:SetSize(340, 1)
    Window.scroll:SetScrollChild(Window.content)

    -- The empty body replaces the whole list when nothing was caught yet: two
    -- lines centered on the scroll frame, both grey. Parented to the frame
    -- rather than the scroll child: Refresh hides the scroll frame when there
    -- are no catches, which would hide a child text along with it.
    Window.empty = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    Window.empty:SetPoint("CENTER", Window.scroll)
    Window.empty:SetTextColor(0.6, 0.6, 0.6)
    Window.empty:SetJustifyH("CENTER")
    Window.empty:SetJustifyV("MIDDLE")
    Window.empty:SetText(Window.EMPTY_LINES[1] .. "\n" .. Window.EMPTY_LINES[2])

    -- The grey footer under everything: prices and age, filled by Refresh. It
    -- starts wrapped to its own width; the two lines of height come from the
    -- text itself, since a fixed height would crop longer messages.
    Window.footer = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    Window.footer:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 16, 14)
    Window.footer:SetWidth(370)
    Window.footer:SetWordWrap(true)
    Window.footer:SetTextColor(0.6, 0.6, 0.6)

    Window.pool = {}
end

-- Fill every widget from the newest saved log. Nothing happens without a built
-- visible frame and a database, so the window never writes before it is open.
function Window.Refresh()
    local frame = Window.frame
    if frame == nil then
        return
    end
    if type(frame.IsShown) == "function" and frame:IsShown() ~= true then
        return
    end
    if ns.db == nil then
        return
    end

    setHeader()

    local guid = (_G.UnitGUID ~= nil and type(_G.UnitGUID) == "function") and _G.UnitGUID("player") or nil
    local zones = ns.Catches.Zones(ns.db, guid, Window.PriceFn, _G.time())

    -- No zones means the empty body says it, and the list and footer stay
    -- away until the first fish lands.
    if type(zones) ~= "table" or #zones == 0 then
        Window.empty:Show()
        Window.scroll:Hide()
        Window.footer:Hide()
        return
    end
    Window.empty:Hide()
    Window.scroll:Show()
    Window.footer:Show()

    -- Item names come from the market cache the way the bar reads them, with
    -- the old tooltip lookup behind it; neither exists on a stripped client,
    -- and then Lines falls back to "item <id>".
    local nameOf
    if _G.C_Item ~= nil and type(_G.C_Item.GetItemNameByID) == "function" then
        nameOf = function(itemID)
            return _G.C_Item.GetItemNameByID(itemID)
        end
    elseif type(_G.GetItemInfo) == "function" then
        nameOf = function(itemID)
            return _G.GetItemInfo(itemID)
        end
    end

    local lines = Window.Lines(zones, nameOf)
    drawLines(lines)

    -- Footer from the zone summaries: the valued price, the scan age. The now
    -- argument matches the Zones call above, so both quote the same moment.
    local footer = Window.Footer(zones, _G.time())
    Window.footer:SetText(type(footer) == "string" and footer or "")
end

-- Open the window: build it once, then show and fill it.
function Window.Show()
    Window.Build()
    if Window.frame ~= nil then
        Window.frame:Show()
        Window.Refresh()
    end
end

-- Close the window when it exists.
function Window.Hide()
    if Window.frame ~= nil then
        Window.frame:Hide()
    end
end

-- Flip between shown and hidden.
function Window.Toggle()
    if Window.IsShown() then
        Window.Hide()
    else
        Window.Show()
    end
end

-- Whether the window is built and open.
function Window.IsShown()
    return Window.frame ~= nil and Window.frame:IsShown() == true
end

ns.CatchesWindow = Window