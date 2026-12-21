local _, ns = ...

local Body = {}

-- The pure text of the "This session" tab: no frames, no saved state, just
-- the strings the tab draws. Every function here tolerates bad input by
-- answering nil or a safe default instead of throwing, because the tab is
-- painted from snapshots that may be partial.

-- Read one formatted moment through the client date function. It is reached
-- through _G.date so a test can stub it and never depend on the machine time
-- zone, and the call runs inside pcall so a broken client date cannot break
-- the whole tab.
local function dateText(fmt, ts)
    if type(_G.date) ~= "function" then
        return nil
    end
    local ok, text = pcall(_G.date, fmt, ts)
    if ok and type(text) == "string" then
        return text
    end
    return nil
end

-- The clock time of a session moment, like "3:42 PM": the client date with
-- the leading zero of the hour stripped. nil when ts is not a number or the
-- client has no date function, so the caller decides what unknown looks
-- like.
function Body.TimeText(ts)
    if type(ts) ~= "number" then
        return nil
    end
    local text = dateText("%I:%M %p", ts)
    if text == nil then
        return nil
    end
    return (text:gsub("^0(%d:%d%d %a%a)", "%1"))
end

-- The date of a session moment, like "Dec 21": the client date with the
-- leading zero of the day stripped. nil under the same conditions as
-- TimeText.
function Body.DateText(ts)
    if type(ts) ~= "number" then
        return nil
    end
    local text = dateText("%b %d", ts)
    if text == nil then
        return nil
    end
    return (text:gsub(" (%d)%d$", " %1"))
end

-- One day of seconds, the yard the day lines below measure in.
local DAY = 86400

-- The calendar day of a timestamp as "YYYY-MM-DD", the shape the day
-- comparison below compares.
local function dayKey(ts)
    return dateText("%Y-%m-%d", ts)
end

-- How a session moment reads against now: "today" on the same calendar day,
-- "yesterday" on the day before, else a whole day count like "3d ago". The
-- count never claims less than one day, so a moment a few hours back still
-- reads as a day ago rather than nothing. nil when an input is not a number
-- or the client has no date function.
function Body.DayText(now, ts)
    if type(now) ~= "number" or type(ts) ~= "number" then
        return nil
    end
    local today = dayKey(now)
    local thatDay = dayKey(ts)
    if today == nil or thatDay == nil then
        return nil
    end
    if thatDay == today then
        return "today"
    end
    if dayKey(now - DAY) == thatDay then
        return "yesterday"
    end
    local days = math.floor((now - ts) / DAY)
    if days < 1 then
        days = 1
    end
    return days .. "d ago"
end

-- Turn the live session snapshot into the whole text of the "This session"
-- tab: state says which body to draw, header the one line under the title,
-- note the grey line when there is no catch yet, worthNote the price
-- sentence, rows the catch rows, and total the count and worth summary.
-- snap is the Session.Snapshot result or nil. ctx carries poleWorn, now,
-- nameOf and priceFn and may be nil or partial, because a caller may ask
-- with less than all of it.
function Body.SessionModel(snap, ctx)
    ctx = type(ctx) == "table" and ctx or {}
    local now = type(ctx.now) == "number" and ctx.now or nil

    -- No session at all: the pole state picks the sentence. The pole worn
    -- answer promises the first catch; without it the text only asks for
    -- the pole.
    if type(snap) ~= "table" then
        local note = "No session yet. Put the pole on and fish to start one."
        if ctx.poleWorn == true then
            note = "Pole on. Your first catch starts a session."
        end
        return {
            state = "nosession",
            header = nil,
            note = note,
            worthNote = nil,
            rows = {},
            total = { count = 0, worth = "" },
        }
    end

    -- The header names the moment the session began. It is never called the
    -- pole on time unless the session really knows the pole opened it, since
    -- a session opened by a catch has no pole moment to point at. n is the
    -- whole minutes since the start, floored at zero so a clock that runs
    -- backwards still reads 0 min. The clock text may be missing on a
    -- stripped client, and then the header says an unknown time.
    local header = nil
    if type(snap.startedAt) == "number" then
        local minutes = 0
        if now ~= nil then
            minutes = math.max(0, math.floor((now - snap.startedAt) / 60))
        end
        local when = Body.TimeText(snap.startedAt) or "an unknown time"
        if snap.poleOnKnown == true then
            header = "Since the pole went on at " .. when .. " (" .. minutes .. " min)"
        else
            header = "First catch " .. when .. " (" .. minutes .. " min)"
        end
    end

    -- A session without a catch yet still shows the header: the moment it
    -- began is worth keeping even while the count stays at zero.
    if type(snap.fish) ~= "number" or snap.fish == 0 then
        return {
            state = "empty",
            header = header,
            note = "No fish caught yet this session.",
            worthNote = nil,
            rows = {},
            total = { count = 0, worth = "" },
        }
    end

    -- One row per snapshot entry, in the snapshot order. The name falls back
    -- to "item <id>" when no name is cached, because the count is known even
    -- before the tooltip is. priceFn runs inside a pcall, so a lookup that
    -- throws or answers junk simply leaves the row unpriced instead of
    -- breaking the list; a price only counts when it is a table with a
    -- numeric unit above zero. The seen of each priced row feeds the oldest
    -- seen time of the whole worth, the weakest link the age quotes.
    local rows = {}
    local totalWorth = 0
    local hasPrice = false
    local hasUnpriced = false
    local oldestSeen = nil
    local snapRows = type(snap.rows) == "table" and snap.rows or {}
    for index = 1, #snapRows do
        local entry = snapRows[index]
        if type(entry) == "table" then
            local itemID = type(entry.itemID) == "number" and entry.itemID or nil
            local count = type(entry.count) == "number" and entry.count or 0
            local name = nil
            if type(ctx.nameOf) == "function" then
                local ok, value = pcall(ctx.nameOf, itemID)
                if ok and type(value) == "string" and value ~= "" then
                    name = value
                end
            end
            if name == nil then
                name = "item " .. tostring(itemID)
            end
            local worth = nil
            if itemID ~= nil and count > 0 and type(ctx.priceFn) == "function" then
                local ok, price = pcall(ctx.priceFn, itemID)
                if ok and type(price) == "table"
                    and type(price.unit) == "number" and price.unit > 0
                then
                    local total = price.unit * count
                    worth = ns.Data.MoneyText(total) or "?"
                    totalWorth = totalWorth + total
                    hasPrice = true
                    if type(price.seen) == "number"
                        and (oldestSeen == nil or price.seen < oldestSeen)
                    then
                        oldestSeen = price.seen
                    end
                end
            end
            if worth == nil then
                hasUnpriced = true
            end
            rows[#rows + 1] = {
                itemID = itemID,
                name = name,
                count = count,
                worth = worth or "?",
            }
        end
    end

    -- The price sentence: when any row is priced, the text quotes the oldest
    -- seen among them and admits the age is unknown when no time arrived.
    -- Unpriced rows are named so the missing part of the total is not a
    -- mystery. With nothing priced the sentence waits for the first market
    -- scan instead of claiming a value.
    local worthNote = nil
    if hasPrice then
        worthNote = "last Market price, "
            .. (ns.Data.AgeText(now, oldestSeen) or "age unknown")
        if hasUnpriced then
            worthNote = worthNote .. "; ? has no price and is left out of the total"
        end
    else
        worthNote = "No Market prices yet. Mehlo Market fills them in after a scan."
    end

    -- The total counts every fish of the snapshot, but the worth covers only
    -- the priced rows, so the sum never pretends the unpriced fish are worth
    -- nothing. MoneyText can refuse a total, and then the cell stays empty.
    return {
        state = "rows",
        header = header,
        note = nil,
        worthNote = worthNote,
        rows = rows,
        total = {
            count = snap.fish,
            worth = hasPrice and (ns.Data.MoneyText(totalWorth) or "") or "",
        },
    }
end

ns.Body = Body