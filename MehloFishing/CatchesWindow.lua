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

ns.CatchesWindow = Window