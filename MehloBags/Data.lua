local _, ns = ...

local Data = {}
ns.Data = Data

local SLOTS = { "bags", "bank", "mail" }
local ITEM_LISTS = { bags = "bagItems", bank = "bankItems", mail = "mailItems" }
-- The bag groups the scan writes and the Bags view draws a section for.
local BAG_GROUPS = { bags = true, reagent = true, keyring = true }

-- Keep only positive numeric counts keyed by numeric item IDs.
local function sanitizeCounts(source)
    local counts = {}
    if type(source) == "table" then
        for itemID, count in pairs(source) do
            if type(itemID) == "number" and type(count) == "number" and count > 0 then
                counts[itemID] = count
            end
        end
    end
    return counts
end

-- Keep only well formed slot entries; slot order is preserved.
local function sanitizeItems(source)
    local items = {}
    if type(source) == "table" then
        for index = 1, #source do
            local entry = source[index]
            if type(entry) == "table" and type(entry.itemID) == "number" then
                -- Bound status and location: kept only when well formed, so
                -- junk from a corrupted save cannot survive a reload. bag may
                -- be negative (the keyring is bag -1), but both bag and slot
                -- must be integers. isBound is set through a local: the
                -- `x and v or nil` idiom turns a false v into nil.
                local isBound = nil
                if type(entry.isBound) == "boolean" then
                    isBound = entry.isBound
                end
                items[#items + 1] = {
                    itemID = entry.itemID,
                    count = type(entry.count) == "number" and entry.count or 0,
                    link = type(entry.link) == "string" and entry.link or nil,
                    isBound = isBound,
                    bag = type(entry.bag) == "number"
                        and entry.bag == math.floor(entry.bag) and entry.bag or nil,
                    slot = type(entry.slot) == "number"
                        and entry.slot == math.floor(entry.slot) and entry.slot or nil,
                    -- Bag items are tagged with their section group; keep the
                    -- tag only when it names a section the Bags view draws.
                    group = BAG_GROUPS[entry.group] and entry.group or nil,
                }
            end
        end
    end
    return items
end

-- Bank tabs: keyed by bagID, each entry holds the slot count seen and that
-- tab's item list. A tab that reports 0 slots keeps its previous entry, so
-- only malformed entries are dropped here.
local function sanitizeBankTabs(source)
    local tabs = {}
    if type(source) == "table" then
        for bagID, tab in pairs(source) do
            if type(bagID) == "number" and type(tab) == "table"
                and type(tab.slots) == "number" and tab.slots > 0 then
                tabs[bagID] = {
                    slots = tab.slots,
                    items = sanitizeItems(tab.items),
                }
            end
        end
    end
    return tabs
end

-- Equipped bags by bag ID: a size, and for a bag slot the bag's item id
-- and link. Only whole, positive sizes are kept: a bag cannot hold a
-- fraction of a slot, an infinite size is no size, and a negative one is
-- no size at all.
local function sanitizeBagContainers(source)
    local containers = {}
    if type(source) == "table" then
        for bagID, bag in pairs(source) do
            if type(bagID) == "number" and type(bag) == "table"
                and type(bag.slots) == "number" and bag.slots > 0
                and bag.slots ~= math.huge and bag.slots == math.floor(bag.slots) then
                containers[bagID] = {
                    slots = bag.slots,
                    itemID = type(bag.itemID) == "number" and bag.itemID or nil,
                    link = type(bag.link) == "string" and bag.link or nil,
                }
            end
        end
    end
    return containers
end

local function sanitizeRecord(record)
    if type(record) ~= "table" then
        record = {}
    end
    if type(record.name) ~= "string" then
        record.name = "Unknown"
    end
    if type(record.surname) ~= "string" then
        record.surname = nil
    end
    if type(record.class) ~= "string" then
        record.class = "UNKNOWN"
    end
    -- Header fields are optional: a record without them stays, and a
    -- wrong typed value is dropped rather than saved.
    if type(record.level) ~= "number" then
        record.level = nil
    end
    if type(record.race) ~= "string" then
        record.race = nil
    end
    if type(record.className) ~= "string" then
        record.className = nil
    end
    if type(record.zone) ~= "string" then
        record.zone = nil
    end
    if type(record.money) ~= "number" then
        record.money = 0
    end
    if type(record.lastSeen) ~= "number" then
        record.lastSeen = 0
    end
    record.bags = sanitizeCounts(record.bags)
    record.bank = sanitizeCounts(record.bank)
    record.mail = sanitizeCounts(record.mail)
    record.equipped = sanitizeCounts(record.equipped)
    record.bagItems = sanitizeItems(record.bagItems)
    -- Saved data from before group tags existed lost them during sanitizing;
    -- file those bag items under "bags" so they show up again, and the next
    -- login of the character rescans the real groups.
    for index = 1, #record.bagItems do
        if record.bagItems[index].group == nil then
            record.bagItems[index].group = "bags"
        end
    end
    if type(record.bagSlots) ~= "table" then
        record.bagSlots = {}
    else
        for name, count in pairs(record.bagSlots) do
            if type(name) ~= "string" or type(count) ~= "number" or count < 0 then
                record.bagSlots[name] = nil
            end
        end
    end
    record.bagContainers = sanitizeBagContainers(record.bagContainers)
    record.bankTabs = sanitizeBankTabs(record.bankTabs)
    record.bankItems = sanitizeItems(record.bankItems)
    -- Once per-tab bank entries exist they are the source of truth: rebuild
    -- the flat list and the counts so the record stays self-consistent.
    if next(record.bankTabs) ~= nil then
        record.bankItems = Data.BankItemsFromTabs(record.bankTabs)
        record.bank = Data.Summarize(record.bankItems)
    end
    record.mailItems = sanitizeItems(record.mailItems)
    record.bankSeen = record.bankSeen == true
    if type(record.bankScannedAt) ~= "number" or record.bankScannedAt <= 0 then
        record.bankScannedAt = nil
    end
    record.mailSeen = record.mailSeen == true
    return record
end

local function getCharacters(db)
    if type(db) == "table" and type(db.characters) == "table" then
        return db.characters
    end
    return nil
end

local function containsText(name, text)
    return string.find(string.lower(name), string.lower(text), 1, true) ~= nil
end

local function linkFor(items, itemID)
    if type(items) ~= "table" then
        return nil
    end
    for index = 1, #items do
        local entry = items[index]
        if entry.itemID == itemID and entry.link then
            return entry.link
        end
    end
    return nil
end

-- The anchor points a saved window position may name: a lookup table so
-- each check is a plain index instead of a chain of string comparisons.
local ANCHOR_POINTS = {
    TOPLEFT = true, TOP = true, TOPRIGHT = true,
    LEFT = true, CENTER = true, RIGHT = true,
    BOTTOMLEFT = true, BOTTOM = true, BOTTOMRIGHT = true,
}

function Data.IsAnchorPoint(value)
    return ANCHOR_POINTS[value] == true
end

-- Keep a number only when it is finite and positive: a corrupted save must
-- not hand the window code a width or height it cannot draw with.
local function finitePositive(value)
    if type(value) == "number" and value == value
        and value > 0 and value < math.huge then
        return value
    end
    return nil
end

-- Keep a number only when it is finite: NaN and the infinities are not
-- positions on the screen, so they are dropped like any wrong type.
local function finiteNumber(value)
    if type(value) == "number" and value == value
        and value ~= math.huge and value ~= -math.huge then
        return value
    end
    return nil
end

function Data.EnsureDB(db)
    if type(db) ~= "table" then
        db = {}
    end
    if type(db.characters) ~= "table" then
        db.characters = {}
    end
    for guid, record in pairs(db.characters) do
        db.characters[guid] = sanitizeRecord(record)
    end
    if type(db.version) ~= "number" then
        db.version = 1
    end
    if type(db.settings) ~= "table" then
        db.settings = {}
    end
    -- Empty slots show by default, so the grid is the character's real
    -- slots. Saves from before this default carry the old "off" without the
    -- player having chosen it: they are switched on once, after which the
    -- player's own choice stands.
    if db.settings.showEmptyDefaultOn ~= true then
        db.settings.showEmpty = true
        db.settings.showEmptyDefaultOn = true
    end
    if db.settings.showEmpty ~= false then
        db.settings.showEmpty = true
    end
    -- Show keyring on by default; an explicit false must survive
    -- and corrupted saves go to the on default.
    if type(db.settings.showKeyring) ~= "boolean" then
        db.settings.showKeyring = true
    end
    if db.settings.replaceBags ~= true then
        db.settings.replaceBags = false
    end
    -- A corrupted save must never reach the window code; the window code
    -- clamps the numbers to the screen at apply time.
    db.settings.windowWidth = finitePositive(db.settings.windowWidth)
    db.settings.windowHeight = finitePositive(db.settings.windowHeight)
    local windowPoint = db.settings.windowPoint
    if type(windowPoint) == "table"
        and Data.IsAnchorPoint(windowPoint.point)
        and Data.IsAnchorPoint(windowPoint.relPoint)
        and finiteNumber(windowPoint.x) ~= nil
        and finiteNumber(windowPoint.y) ~= nil then
        -- Rebuild the table so unknown extra keys from the save are dropped.
        db.settings.windowPoint = {
            point = windowPoint.point,
            relPoint = windowPoint.relPoint,
            x = windowPoint.x,
            y = windowPoint.y,
        }
    else
        db.settings.windowPoint = nil
    end
    return db
end

function Data.DisplayName(record)
    if type(record) ~= "table" or type(record.name) ~= "string" then
        return "Unknown"
    end
    if type(record.surname) == "string" and record.surname ~= "" then
        return record.name .. " " .. record.surname
    end
    return record.name
end

function Data.Summarize(items)
    local totals = {}
    if type(items) ~= "table" then
        return totals
    end
    for index = 1, #items do
        local entry = items[index]
        if type(entry) == "table" and type(entry.itemID) == "number"
            and type(entry.count) == "number" and entry.count > 0 then
            totals[entry.itemID] = (totals[entry.itemID] or 0) + entry.count
        end
    end
    return totals
end

-- Flat bank item list in bagID order, built from the per-tab entries.
function Data.BankItemsFromTabs(bankTabs)
    local items = {}
    if type(bankTabs) ~= "table" then
        return items
    end
    local bagIDs = {}
    for bagID in pairs(bankTabs) do
        bagIDs[#bagIDs + 1] = bagID
    end
    table.sort(bagIDs)
    for index = 1, #bagIDs do
        local tab = bankTabs[bagIDs[index]]
        local tabItems = type(tab) == "table" and tab.items or nil
        if type(tabItems) == "table" then
            for itemIndex = 1, #tabItems do
                items[#items + 1] = tabItems[itemIndex]
            end
        end
    end
    return items
end

function Data.CountItem(db, itemID)
    local rows = {}
    local grandTotal = 0
    local characters = getCharacters(db)
    if characters then
        for guid, record in pairs(characters) do
            local bags = (record.bags and record.bags[itemID]) or 0
            local bank = (record.bank and record.bank[itemID]) or 0
            local mail = (record.mail and record.mail[itemID]) or 0
            local equipped = (record.equipped and record.equipped[itemID]) or 0
            local total = bags + bank + mail + equipped
            if total > 0 then
                rows[#rows + 1] = {
                    guid = guid,
                    name = Data.DisplayName(record),
                    bags = bags,
                    bank = bank,
                    mail = mail,
                    equipped = equipped,
                    total = total,
                }
                grandTotal = grandTotal + total
            end
        end
    end
    table.sort(rows, function(a, b)
        if a.total ~= b.total then
            return a.total > b.total
        end
        return a.name < b.name
    end)
    return rows, grandTotal
end

function Data.Search(db, text, nameOf)
    local results = {}
    if type(text) ~= "string" or text == "" or type(nameOf) ~= "function" then
        return results
    end
    local characters = getCharacters(db)
    if not characters then
        return results
    end
    for guid, record in pairs(characters) do
        for slotIndex = 1, #SLOTS do
            local where = SLOTS[slotIndex]
            local counts = record[where]
            if type(counts) == "table" then
                for itemID in pairs(counts) do
                    local link = linkFor(record[ITEM_LISTS[where]], itemID)
                    local itemName = nameOf(itemID, link)
                    if itemName and containsText(itemName, text) then
                        results[#results + 1] = {
                            guid = guid,
                            name = Data.DisplayName(record),
                            itemID = itemID,
                            link = link,
                            where = where,
                            count = counts[itemID],
                        }
                    end
                end
            end
        end
    end
    return results
end

function Data.TotalMoney(db)
    local total = 0
    local characters = getCharacters(db)
    if characters then
        for _, record in pairs(characters) do
            if type(record.money) == "number" then
                total = total + record.money
            end
        end
    end
    return total
end

function Data.Characters(db)
    local list = {}
    local characters = getCharacters(db)
    if characters then
        for guid, record in pairs(characters) do
            list[#list + 1] = { guid = guid, record = record }
        end
    end
    table.sort(list, function(a, b)
        return Data.DisplayName(a.record) < Data.DisplayName(b.record)
    end)
    return list
end

-- Known characters across saves: this addon's own records come first and
-- are listed as they are saved, then characters known only through
-- sibling addons' saved tables. Those are copied into fresh tables that
-- keep only the identity fields, so no reference into a sibling save
-- leaves this function and a shared guid is never listed twice.
function Data.KnownCharacters(db, siblingDBs)
    local list = {}
    local seen = {}
    local characters = getCharacters(db)
    if characters then
        for guid, record in pairs(characters) do
            seen[guid] = true
            list[#list + 1] = { guid = guid, record = record, unrecorded = false }
        end
    end
    if type(siblingDBs) == "table" then
        for index = 1, #siblingDBs do
            local siblingDB = siblingDBs[index]
            local siblingCharacters = type(siblingDB) == "table" and siblingDB.characters or nil
            if type(siblingCharacters) == "table" then
                for guid, record in pairs(siblingCharacters) do
                    if type(guid) == "string" and not seen[guid]
                        and type(record) == "table" and type(record.name) == "string" then
                        seen[guid] = true
                        list[#list + 1] = {
                            guid = guid,
                            unrecorded = true,
                            record = {
                                name = record.name,
                                surname = type(record.surname) == "string" and record.surname or nil,
                                class = type(record.class) == "string" and record.class or nil,
                                level = type(record.level) == "number" and record.level or nil,
                            },
                        }
                    end
                end
            end
        end
    end
    table.sort(list, function(a, b)
        if a.unrecorded ~= b.unrecorded then
            -- Recorded characters sort before sibling-only ones.
            return b.unrecorded
        end
        local nameA = Data.DisplayName(a.record)
        local nameB = Data.DisplayName(b.record)
        if nameA ~= nameB then
            return nameA < nameB
        end
        return tostring(a.guid) < tostring(b.guid)
    end)
    return list
end
