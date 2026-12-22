local _, ns = ...
local Window = {}
ns.Window = Window

-- Mehlo Market's own small window (prices age, the tooltip checkboxes,
-- known professions).

Window.WIDTH = 340
Window.HEIGHT = 300
Window.NOTE_HEIGHT = 16
Window.TICK_SECONDS = 1

-- How long ago a price was seen, as text. nil unless both times are
-- numbers; a negative age (seen in the future) counts as 0.
function Window.AgeText(now, seen)
    if type(now) ~= "number" or type(seen) ~= "number" then
        return nil
    end
    local age = now - seen
    if age < 0 then
        age = 0
    end
    local n, unit
    if age < 60 then
        return "just now"
    elseif age < 3600 then
        n, unit = math.floor(age / 60), "minute"
    elseif age < 86400 then
        n, unit = math.floor(age / 3600), "hour"
    else
        n, unit = math.floor(age / 86400), "day"
    end
    return n .. " " .. unit .. (n == 1 and "" or "s") .. " old"
end

-- The age line for the window: how fresh the price data is. A delivered
-- snapshot's time wins; without one, the newest price's seen time stands
-- in (a cancelled or partial scan stores prices without a delivery time).
-- db may be nil or not a table: then it is treated as empty.
function Window.PriceAge(db, now, newestSeen)
    if type(db) ~= "table" then
        db = nil
    end
    if ns.Market.SnapshotLoading(db, now) then
        return "loading", false
    end
    local seen = newestSeen
    if db and type(db.replicateDelivered) == "number" then
        seen = db.replicateDelivered
    end
    local text = Window.AgeText(now, seen)
    if text then
        return text, false
    end
    return "none yet", true
end

-- Count the entries with a listed price, and the newest seen time among
-- them. Entries with only history (no listing) do not count.
function Window.CountPrices(db)
    local prices = type(db) == "table" and type(db.prices) == "table"
        and db.prices or nil
    if not prices then
        return 0, nil
    end
    local count = 0
    local newestSeen = nil
    for _, entry in pairs(prices) do
        if type(entry) == "table" and type(entry.unit) == "number" then
            count = count + 1
            if type(entry.seen) == "number"
                and (newestSeen == nil or entry.seen > newestSeen) then
                newestSeen = entry.seen
            end
        end
    end
    return count, newestSeen
end

-- Fraction of the width/height an anchor name sits at: LEFT is 0, RIGHT
-- is 1, otherwise centred; BOTTOM is 0, TOP is 1, otherwise centred.
local function anchorFraction(name, low, high)
    if string.find(name, low, 1, true) then
        return 0
    elseif string.find(name, high, 1, true) then
        return 1
    end
    return 0.5
end

-- Whether a window of that size put at place = { point, relPoint, x, y }
-- is reachable on the screen. The title bar must stay on screen so the
-- window can be dragged.
function Window.ValidPlace(place, screenW, screenH, width, height)
    if type(place) ~= "table" or type(place.point) ~= "string"
        or type(place.relPoint) ~= "string"
        or type(place.x) ~= "number" or type(place.y) ~= "number" then
        return false
    end
    if type(screenW) ~= "number" or type(screenH) ~= "number" then
        return true
    end
    local fx = anchorFraction(place.relPoint, "LEFT", "RIGHT")
        * screenW + place.x - anchorFraction(place.point, "LEFT", "RIGHT") * width
    local fy = anchorFraction(place.relPoint, "BOTTOM", "TOP")
        * screenH + place.y - anchorFraction(place.point, "BOTTOM", "TOP") * height
    local left = fx
    local bottom = fy
    local top = bottom + height
    return (math.min(left + width, screenW) - math.max(left, 0) >= 40)
        and top >= 40 and top <= screenH + 1
end
