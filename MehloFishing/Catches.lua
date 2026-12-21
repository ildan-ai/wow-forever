local _, ns = ...

local Catches = {}

-- Store what is known about one character on the account. The record is only
-- written when the database shape and the identity arguments are all usable,
-- so a bad call can never poison the saved data. Surname, level and class are
-- kept only when they carry a usable value, because the saved shape marks
-- them optional.
function Catches.SetCharacter(db, guid, name, surname, level, class)
    if type(db) ~= "table" or type(db.characters) ~= "table" then
        return
    end
    if type(guid) ~= "string" or type(name) ~= "string" then
        return
    end
    local record = { name = name }
    if type(surname) == "string" and surname ~= "" then
        record.surname = surname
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
