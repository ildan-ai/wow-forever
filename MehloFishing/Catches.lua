local _, ns = ...

local Catches = {}

-- Store what is known about one character on the account. The record is only
-- written when the database shape and the identity arguments are all usable,
-- so a bad call can never poison the saved data. Surname, level and class are
-- kept only when they carry a usable value, because the saved shape marks
-- them optional. A call with no last name keeps the saved one while the
-- first name is unchanged.
function Catches.SetCharacter(db, guid, name, surname, level, class)
    if type(db) ~= "table" or type(db.characters) ~= "table" then
        return
    end
    if type(guid) ~= "string" or type(name) ~= "string" then
        return
    end
    local record = { name = name }
    local saved = db.characters[guid]
    if type(surname) == "string" and surname ~= "" then
        record.surname = surname
    elseif type(saved) == "table" and saved.name == name then
        record.surname = saved.surname
    end
    if type(level) == "number" then
        record.level = level
    end
    if type(class) == "string" then
        record.class = class
    end
    db.characters[guid] = record
end

-- Add one catch of an item to the saved log. Every argument is checked first,
-- because the database is shared across the whole account and a corrupt key
-- would break lookups for everyone. itemID and count are required to be whole
-- numbers: fractions cannot be counted in a save. An existing entry only has
-- its count raised and its last time moved, so first keeps the oldest known
-- moment the item was caught.
function Catches.Record(db, guid, zone, itemID, count, now)
    if type(db) ~= "table" or type(db.catches) ~= "table" then
        return false
    end
    if type(guid) ~= "string" or guid == "" then
        return false
    end
    if type(zone) ~= "string" or zone == "" then
        return false
    end
    if type(itemID) ~= "number" or itemID ~= math.floor(itemID) or itemID <= 0 then
        return false
    end
    if type(count) ~= "number" or count ~= math.floor(count) or count < 1 then
        return false
    end
    if type(now) ~= "number" then
        return false
    end
    local byGuid = db.catches[guid]
    if type(byGuid) ~= "table" then
        byGuid = {}
        db.catches[guid] = byGuid
    end
    local byZone = byGuid[zone]
    if type(byZone) ~= "table" then
        byZone = {}
        byGuid[zone] = byZone
    end
    local entry = byZone[itemID]
    if type(entry) ~= "table" then
        byZone[itemID] = { count = count, first = now, last = now }
    else
        entry.count = entry.count + count
        entry.last = now
    end
    return true
end

-- Build the display rows for one character: one summary per zone, sorted by
-- zone name ascending, and inside each zone one row per item, sorted by count
-- descending with ties broken by item id ascending. Prices come from priceFn,
-- which may fail for any item, so each call runs inside pcall and a bad result
-- is dropped instead of breaking the whole list. A zone total counts only the
-- priced rows, and oldestSeen is the earliest seen time among those rows. now
-- is accepted for symmetry with callers but never used, so the summaries stay
-- the same no matter when they are built.
function Catches.Zones(db, guid, priceFn, now)
    local zones = {}
    if type(db) ~= "table" or type(db.catches) ~= "table" then
        return zones
    end
    local byGuid = db.catches[guid]
    if type(byGuid) ~= "table" then
        return zones
    end
    for zoneName, byZone in pairs(byGuid) do
        if type(byZone) == "table" then
            local rows = {}
            for itemID, entry in pairs(byZone) do
                -- Entries with a broken count are leftovers of a corrupt save
                -- and would only pollute the totals, so they are skipped.
                if type(entry) == "table" and type(entry.count) == "number" and entry.count >= 1 then
                    local row = { itemID = itemID, count = entry.count }
                    if type(priceFn) == "function" then
                        local ok, result = pcall(priceFn, itemID)
                        if ok and type(result) == "table"
                            and type(result.unit) == "number" and result.unit > 0 then
                            row.unit = result.unit
                            if type(result.seen) == "number" then
                                row.seen = result.seen
                            end
                            row.total = result.unit * entry.count
                        end
                    end
                    rows[#rows + 1] = row
                end
            end
            table.sort(rows, function(a, b)
                if a.count ~= b.count then
                    return a.count > b.count
                end
                return a.itemID < b.itemID
            end)
            local fish = 0
            local total = 0
            local hasPrice = false
            local oldestSeen = nil
            for index = 1, #rows do
                local row = rows[index]
                fish = fish + row.count
                if row.total then
                    total = total + row.total
                    hasPrice = true
                    if type(row.seen) == "number" and (oldestSeen == nil or row.seen < oldestSeen) then
                        oldestSeen = row.seen
                    end
                end
            end
            zones[#zones + 1] = {
                zone = zoneName,
                fish = fish,
                total = hasPrice and total or nil,
                oldestSeen = oldestSeen,
                rows = rows,
            }
        end
    end
    table.sort(zones, function(a, b)
        return a.zone < b.zone
    end)
    return zones
end

-- Count one session for the player in a zone. Returns false without change
-- unless db is a table, db.sessions is a table, and both guid and zone are
-- non-empty strings; otherwise db.sessions[guid][zone] (creating tables as
-- needed) is raised by one and true is returned. Sessions are only counted
-- going forward, so an old save simply shows no number.
function Catches.CountSession(db, guid, zone)
    if type(db) ~= "table" or type(db.sessions) ~= "table" then
        return false
    end
    if type(guid) ~= "string" or guid == "" then
        return false
    end
    if type(zone) ~= "string" or zone == "" then
        return false
    end
    local byGuid = db.sessions[guid]
    if type(byGuid) ~= "table" then
        byGuid = {}
        db.sessions[guid] = byGuid
    end
    local value = byGuid[zone]
    if type(value) ~= "number" then
        value = 0
    end
    byGuid[zone] = value + 1
    return true
end

-- Fold one character's catches across zones into a lifetime view: rows are
-- one per item id with counts summed over all zones, priced through priceFn
-- exactly like Zones does. The result carries totals, the rows sorted by
-- count desc then itemID asc, and the zone summaries sorted by fish desc then
-- zone name asc, each with its session count when one was recorded. A bad
-- shape gives back the empty summary instead.
function Catches.Lifetime(db, guid, priceFn)
    if type(db) ~= "table" or type(db.catches) ~= "table" then
        return { fish = 0, unpriced = 0, rows = {}, zones = {} }
    end
    local byGuid = db.catches[guid]
    if type(byGuid) ~= "table" then
        return { fish = 0, unpriced = 0, rows = {}, zones = {} }
    end
    local items = {}
    local itemOrder = {}
    local fish = 0
    local worth = 0
    local hasWorth = false
    local unpriced = 0
    local oldestSeen = nil
    local earliest = nil
    local zones = {}
    local sessionsByGuid = (type(db.sessions) == "table") and db.sessions[guid] or nil
    for zoneName, byZone in pairs(byGuid) do
        if type(byZone) == "table" then
            local zoneFish = 0
            for itemID, entry in pairs(byZone) do
                -- Entries whose count is not a whole number >= 1 are corrupt
                -- leftovers and are skipped, same rule as Zones.
                if type(entry) == "table" and type(entry.count) == "number" and entry.count >= 1 then
                    local agg = items[itemID]
                    if type(agg) ~= "table" then
                        agg = { itemID = itemID, count = entry.count, last = entry.last }
                        items[itemID] = agg
                        itemOrder[#itemOrder + 1] = itemID
                    else
                        agg.count = agg.count + entry.count
                        if type(entry.last) == "number"
                            and (type(agg.last) ~= "number" or entry.last > agg.last)
                        then
                            agg.last = entry.last
                        end
                    end
                    zoneFish = zoneFish + entry.count
                    fish = fish + entry.count
                    if type(entry.first) == "number"
                        and (earliest == nil or entry.first < earliest)
                    then
                        earliest = entry.first
                    end
                end
            end
            if zoneFish > 0 then
                local sessions = nil
                if type(sessionsByGuid) == "table" then
                    local value = sessionsByGuid[zoneName]
                    if type(value) == "number" and value >= 1 then
                        sessions = value
                    end
                end
                zones[#zones + 1] = { zone = zoneName, fish = zoneFish, sessions = sessions }
            end
        end
    end
    local rows = {}
    for index = 1, #itemOrder do
        rows[#rows + 1] = items[itemOrder[index]]
    end
    -- Price once per item: each row is looked up a single time, so an item caught
    -- in several zones contributes its summed total only once and every unpriced
    -- row counts toward `unpriced` exactly one time.
    for index = 1, #rows do
        local row = rows[index]
        if type(priceFn) == "function" then
            local ok, result = pcall(priceFn, row.itemID)
            if ok and type(result) == "table"
                and type(result.unit) == "number" and result.unit > 0
            then
                row.unit = result.unit
                row.total = result.unit * row.count
                worth = worth + row.total
                hasWorth = true
                if type(result.seen) == "number"
                    and (oldestSeen == nil or result.seen < oldestSeen)
                then
                    oldestSeen = result.seen
                end
            else
                row.unit = nil
                row.total = nil
                unpriced = unpriced + 1
            end
        else
            row.unit = nil
            row.total = nil
            unpriced = unpriced + 1
        end
    end
    table.sort(rows, function(a, b)
        if a.count ~= b.count then
            return a.count > b.count
        end
        return a.itemID < b.itemID
    end)
    table.sort(zones, function(a, b)
        if a.fish ~= b.fish then
            return a.fish > b.fish
        end
        return a.zone < b.zone
    end)
    return {
        fish = fish,
        worth = hasWorth and worth or nil,
        unpriced = unpriced,
        oldestSeen = oldestSeen,
        earliest = earliest,
        rows = rows,
        zones = zones,
    }
end

-- Hand out a fresh copy of one character's saved catches. Only count, first
-- and last are copied because those are the fields the save defines; anything
-- else would be data that does not belong to the record. Callers may change
-- the result as much as they like, since nothing inside shares a table with
-- the saved database.
function Catches.Copy(db, guid)
    local copy = {}
    if type(db) ~= "table" or type(db.catches) ~= "table" then
        return copy
    end
    local byGuid = db.catches[guid]
    if type(byGuid) ~= "table" then
        return copy
    end
    for zone, byZone in pairs(byGuid) do
        if type(byZone) == "table" then
            local zoneCopy = {}
            for itemID, entry in pairs(byZone) do
                if type(entry) == "table" then
                    zoneCopy[itemID] = { count = entry.count, first = entry.first, last = entry.last }
                end
            end
            copy[zone] = zoneCopy
        end
    end
    return copy
end

ns.Catches = Catches
