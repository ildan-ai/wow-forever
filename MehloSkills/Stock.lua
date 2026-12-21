local _, ns = ...

local Stock = {}
ns.Stock = Stock

-- A pure index over the bag addon's saved data: what each character
-- holds in bags, bank and mail, what a viewer elsewhere can actually
-- use, and how many crafts a reagent list allows. The module reads no
-- globals and touches no UI, so tests can load it standalone.

Stock.builds = 0

-- Place order for sorting: bags, then bank, then mail. A fixed rank
-- table instead of string order keeps the output stable and explicit.
local placeRank = { bags = 1, bank = 2, mail = 3 }

-- Bank items: the flat list wins when it holds anything, otherwise the
-- tabs contribute in ascending bagID order (skipping junk keys and tabs).
local function bankSource(record)
    local flat = record.bankItems
    if type(flat) == "table" and next(flat) ~= nil then
        return flat
    end
    local tabs = record.bankTabs
    if type(tabs) ~= "table" then
        return nil
    end
    local ids = {}
    for id in pairs(tabs) do
        if type(id) == "number" then
            ids[#ids + 1] = id
        end
    end
    table.sort(ids, function(a, b)
        return a < b
    end)
    local merged = {}
    for _, id in ipairs(ids) do
        local tab = tabs[id]
        if type(tab) == "table" and type(tab.items) == "table" then
            for _, entry in ipairs(tab.items) do
                merged[#merged + 1] = entry
            end
        end
    end
    return merged
end

-- A saved entry joins the index only when it identifies a real item
-- with a positive finite stack; everything else collapses to nothing.
local function validEntry(entry)
    if type(entry) ~= "table" then
        return false
    end
    local itemID = entry.itemID
    local count = entry.count
    return type(itemID) == "number" and itemID > 0
        and type(count) == "number" and count >= 1 and count < math.huge
end

-- The seen stamp for a place: lastSeen for bags and mail, the bank
-- scan time for bank, and only when it is a number above 0.
local function seenStamp(record, place)
    local key = place == "bank" and "bankScannedAt" or "lastSeen"
    local value = record[key]
    if type(value) == "number" and value > 0 then
        return value
    end
    return nil
end

-- One accumulator per (item, guid, place) so stacks in the same place
-- add up instead of listing as separate holders.
local function holderFor(index, itemID, guid, place, record)
    local perItem = index.items[itemID]
    if not perItem then
        perItem = {}
        index.items[itemID] = perItem
    end
    local holder = perItem[guid .. "/" .. place]
    if not holder then
        holder = {
            guid = guid,
            place = place,
            count = 0,
            bound = 0,
            seen = seenStamp(record, place),
        }
        perItem[guid .. "/" .. place] = holder
        perItem[#perItem + 1] = holder
    end
    return holder
end

local function addList(index, record, guid, place, list)
    for _, entry in ipairs(list) do
        if validEntry(entry) then
            local holder = holderFor(index, entry.itemID, guid, place, record)
            holder.count = holder.count + entry.count
            -- Only an explicit true marks a stack as soulbound; a nil
            -- or false flag means the copies stay usable elsewhere.
            if entry.isBound == true then
                holder.bound = holder.bound + entry.count
            end
        end
    end
end

-- Build the index from scratch. Worn gear never joins in: the equipped
-- field is a separate shape this module does not read.
function Stock.Build(bagsDB)
    Stock.builds = Stock.builds + 1
    local index = { items = {}, known = {}, recorded = {} }
    if type(bagsDB) ~= "table" or type(bagsDB.characters) ~= "table" then
        return index
    end
    for guid, record in pairs(bagsDB.characters) do
        if type(guid) == "string" and type(record) == "table" then
            -- A record without a bag list was never bag-scanned, so its
            -- bags are unknown, not empty; only a record that carries a
            -- bag list (even an empty one) counts as known, so an old
            -- bag count can never read as a current one.
            if type(record.bagItems) == "table" then
                index.known[guid] = true
                addList(index, record, guid, "bags", record.bagItems)
            end
            local bankItems = bankSource(record)
            if bankItems then
                addList(index, record, guid, "bank", bankItems)
            end
            if type(record.mailItems) == "table" then
                addList(index, record, guid, "mail", record.mailItems)
            end
            -- Remember which places this record was ever scanned at, so
            -- callers can tell "empty because scanned" from "never seen".
            -- Each place needs positive proof: a list proves it was read
            -- even when empty, but an empty merged bank list does not,
            -- because bankSource also returns one when no tab is usable.
            local marks = {}
            if type(record.bagItems) == "table" then
                marks.bags = true
            end
            if type(record.mailItems) == "table" then
                marks.mail = true
            end
            if record.bankSeen == true then
                marks.bank = true
            end
            if type(record.bankScannedAt) == "number" and record.bankScannedAt > 0 then
                marks.bank = true
            end
            local bankList = bankSource(record)
            if type(bankList) == "table" and #bankList > 0 then
                marks.bank = true
            end
            index.recorded[guid] = marks
        end
    end
    -- Order each item's holders by guid, then by the fixed place rank.
    for _, perItem in pairs(index.items) do
        table.sort(perItem, function(a, b)
            if a.guid ~= b.guid then
                return a.guid < b.guid
            end
            return placeRank[a.place] < placeRank[b.place]
        end)
    end
    return index
end

-- The cache for Get: a snapshot of the shape of the saved data plus the
-- index built from it. Rebuilding only happens when something changed.
local cache = nil

-- A cheap fingerprint of the data: table references, guid count,
-- timestamps and list lengths only. Item lists are never walked, so
-- calling Get stays far cheaper than building.
local function snapshotOf(bagsDB)
    local snap = { guids = {}, records = {}, db = bagsDB, chars = bagsDB.characters }
    local n = 0
    for guid, record in pairs(bagsDB.characters) do
        if type(guid) == "string" then
            n = n + 1
            snap.guids[guid] = true
            if type(record) == "table" then
                snap.records[guid] = {
                    lastSeen = record.lastSeen,
                    bankScannedAt = record.bankScannedAt,
                    bagItems = record.bagItems,
                    bankItems = record.bankItems,
                    bankTabs = record.bankTabs,
                    mailItems = record.mailItems,
                    bagLen = type(record.bagItems) == "table" and #record.bagItems or 0,
                    bankLen = type(record.bankItems) == "table" and #record.bankItems or 0,
                    mailLen = type(record.mailItems) == "table" and #record.mailItems or 0,
                }
            end
        end
    end
    snap.guidCount = n
    return snap
end

-- Compare two snapshots: same db and characters tables, the same set
-- of string guids, and for each record the same references, stamp
-- values and list lengths.
local function sameSnapshot(a, b)
    if a.db ~= b.db or a.chars ~= b.chars or a.guidCount ~= b.guidCount then
        return false
    end
    for guid in pairs(a.guids) do
        if not b.guids[guid] then
            return false
        end
    end
    for guid, ra in pairs(a.records) do
        local rb = b.records[guid]
        if not rb then
            return false
        end
        if ra.lastSeen ~= rb.lastSeen or ra.bankScannedAt ~= rb.bankScannedAt then
            return false
        end
        if ra.bagItems ~= rb.bagItems or ra.bankItems ~= rb.bankItems
            or ra.bankTabs ~= rb.bankTabs or ra.mailItems ~= rb.mailItems then
            return false
        end
        if ra.bagLen ~= rb.bagLen or ra.bankLen ~= rb.bankLen or ra.mailLen ~= rb.mailLen then
            return false
        end
    end
    return true
end

-- Return the cached index while the data looks unchanged, otherwise
-- rebuild once and remember the new shape.
function Stock.Get(bagsDB)
    if type(bagsDB) ~= "table" or type(bagsDB.characters) ~= "table" then
        return nil
    end
    local snap = snapshotOf(bagsDB)
    if cache and sameSnapshot(cache.snapshot, snap) then
        return cache.index
    end
    local index = Stock.Build(bagsDB)
    cache = { snapshot = snap, index = index }
    return index
end

-- What a viewer can reach from an item across all characters. Bound
-- copies on another character are not material, so they drop out; the
-- owner still counts them. Holders below one copy vanish entirely.
function Stock.Holders(index, itemID, viewerGuid)
    local out = {}
    if type(index) ~= "table" or type(index.items) ~= "table" then
        return out
    end
    local perItem = index.items[itemID]
    if not perItem then
        return out
    end
    for _, holder in ipairs(perItem) do
        local count = holder.count
        if holder.guid ~= viewerGuid then
            count = count - holder.bound
        end
        if count >= 1 then
            out[#out + 1] = {
                guid = holder.guid,
                place = holder.place,
                count = count,
                seen = holder.seen,
            }
        end
    end
    return out
end

-- The raw bag count for one character, bound copies included. Read
-- straight from the index so no viewer filtering applies here.
function Stock.BagCount(index, itemID, guid)
    if type(index) ~= "table" or type(index.items) ~= "table" then
        return 0
    end
    local perItem = index.items[itemID]
    if not perItem then
        return 0
    end
    for _, holder in ipairs(perItem) do
        if holder.guid == guid and holder.place == "bags" then
            return holder.count
        end
    end
    return 0
end

-- Everything a viewer can use, summed over the filtered holders.
function Stock.TotalCount(index, itemID, viewerGuid)
    local total = 0
    for _, holder in ipairs(Stock.Holders(index, itemID, viewerGuid)) do
        total = total + holder.count
    end
    return total
end

-- True only when the index marks this guid as a character it saw.
function Stock.Known(index, guid)
    if type(index) ~= "table" or type(index.known) ~= "table" then
        return false
    end
    return index.known[guid] == true
end

-- True only when the index has positive proof this place was scanned
-- for this guid. Anything but an exact true flag answers false, so a
-- bad index, guid or place can never throw.
function Stock.Recorded(index, guid, place)
    if type(index) ~= "table" or type(index.recorded) ~= "table" then
        return false
    end
    if place ~= "bags" and place ~= "bank" and place ~= "mail" then
        return false
    end
    local marks = index.recorded[guid]
    if type(marks) ~= "table" then
        return false
    end
    return marks[place] == true
end

-- The guids the saved data held, sorted ascending. A fresh list per
-- call so callers can mutate the answer without corrupting the index.
function Stock.Guids(index)
    local out = {}
    if type(index) ~= "table" or type(index.recorded) ~= "table" then
        return out
    end
    for guid in pairs(index.recorded) do
        if type(guid) == "string" then
            out[#out + 1] = guid
        end
    end
    table.sort(out, function(a, b)
        return a < b
    end)
    return out
end

-- The raw counts a viewer can use for one item, split by how far the
-- copies sit from the viewer. Bound copies stay in every bucket for
-- their owner: these are raw holder sums, not viewer filtered ones.
function Stock.Counts(index, itemID, viewerGuid)
    local out = { bags = 0, bagsBank = 0, own = 0, all = 0 }
    if type(index) ~= "table" or type(index.items) ~= "table" then
        return out
    end
    local perItem = index.items[itemID]
    if not perItem then
        return out
    end
    -- One walk over the holders feeds all three buckets at once.
    for _, holder in ipairs(perItem) do
        if holder.guid == viewerGuid then
            out.own = out.own + holder.count
            if holder.place == "bags" or holder.place == "bank" then
                out.bagsBank = out.bagsBank + holder.count
            end
            if holder.place == "bags" then
                out.bags = out.bags + holder.count
            end
        end
    end
    -- all is the shared viewer rule: bound copies on other characters
    -- drop out, everything else counts.
    out.all = Stock.TotalCount(index, itemID, viewerGuid)
    return out
end

-- Everything one character holds in bags and bank, as itemID -> count.
-- Mail and other characters never count. Never nil: a missing index or
-- guid gives an empty table.
function Stock.Held(index, guid)
    local held = {}
    if type(index) ~= "table" or type(index.items) ~= "table" or guid == nil then
        return held
    end
    for itemID, perItem in pairs(index.items) do
        for _, holder in ipairs(perItem) do
            if holder.guid == guid and (holder.place == "bags" or holder.place == "bank") then
                held[itemID] = (held[itemID] or 0) + holder.count
            end
        end
    end
    return held
end

-- A per call memo over Counts: the first question for an item computes
-- and remembers the answer, later questions return that same table.
-- Each Memo call gets its own cache, so no state leaks between callers.
function Stock.Memo(index, viewerGuid)
    local cache = {}
    return function(itemID)
        local cached = cache[itemID]
        if not cached then
            cached = Stock.Counts(index, itemID, viewerGuid)
            cache[itemID] = cached
        end
        return cached
    end
end

-- How many crafts the reagents allow: the scarce reagent decides. Any
-- damaged entry makes the answer unknown, so all entries are checked
-- first; holes are rejected by comparing ipairs length to pairs keys.
function Stock.Crafts(reagents, countOf)
    if type(reagents) ~= "table" or next(reagents) == nil then
        return nil
    end
    local n = 0
    for _ in ipairs(reagents) do
        n = n + 1
    end
    local keys = 0
    for _ in pairs(reagents) do
        keys = keys + 1
    end
    if n ~= keys then
        return nil
    end
    for _, reagent in ipairs(reagents) do
        if type(reagent) ~= "table" then
            return nil
        end
        if type(reagent.id) ~= "number" or reagent.id <= 0
            or type(reagent.qty) ~= "number" or reagent.qty <= 0 then
            return nil
        end
    end
    -- Pool demand per item id: when a schematic lists the same item in
    -- two slots, both slots draw from the same stock.
    local need = {}
    for _, reagent in ipairs(reagents) do
        need[reagent.id] = (need[reagent.id] or 0) + reagent.qty
    end
    local best = nil
    for id, qty in pairs(need) do
        local have = countOf(id)
        if type(have) ~= "number" then
            have = 0
        end
        local crafts = math.floor(have / qty)
        -- Keep the smallest ratio seen so far as the limiting factor.
        if not best or crafts < best then
            best = crafts
        end
    end
    return best
end
