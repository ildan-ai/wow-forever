local _, ns = ...

local Market = {}
ns.Market = Market

-- MehloMarketDB looks like this once EnsureDB has repaired it:
--   { version = 1,
--     prices = { [itemID] = { unit = copper per item (lowest buyout per
--                              unit; nil once a complete scan saw none
--                              listed), seen = epoch seconds of the last
--                              scan that saw it, auctions = how many
--                              priced rows that scan saw, quantity = how
--                              many items they held, history = { { day =
--                              days since the epoch, unit = that day's
--                              lowest unit price }, ... } newest last } },
--     settings = { vendor, buyout, market, disenchant, advice, keep = whether
--                  each tooltip line shows },
--     enchanters = { [characterKey] = enchanting skill, 0 without },
--     replicateRequested = epoch seconds of the last ReplicateItems call,
--     replicateDelivered = epoch seconds of the last snapshot that counted as delivered,
--     replicateCancelled = epoch seconds of the last scan the player cancelled or closed the window on },
--     windowPoint = { point, relPoint, x, y } where the player left the window }
-- Prices are read only: this addon never buys, bids, posts or cancels.

-- A price older than this no longer advises anything; the market moves
-- and an old lowest buyout can quietly become the new high one.
Market.RECENT_SECONDS = 3 * 24 * 60 * 60

-- The market value is the median of the daily lowest prices over this
-- many days; fewer days than MIN_CONFIDENT_DAYS mark it low confidence.
Market.HISTORY_DAYS = 14
Market.MIN_CONFIDENT_DAYS = 3

local SECONDS_PER_DAY = 24 * 60 * 60

-- Which tooltip lines show; each is a checkbox in the settings panel.
Market.LINES = { "vendor", "buyout", "market", "disenchant", "advice", "keep" }

-- Asking Blizzard for a full snapshot is only worth so often: a second
-- scan inside this window is refused by the button.
Market.REPLICATE_COOLDOWN = 15 * 60

-- A delivery only counts as arrived once at least this share of the
-- snapshot's rows were readable: a thin first wave must not start the
-- wait.
Market.DELIVERED_SHARE = 0.5

local function positive(value)
    return type(value) == "number" and value > 0 and value < math.huge
end

function Market.Day(now)
    return math.floor(now / SECONDS_PER_DAY)
end

-- Daily lows: well formed entries only, one per day (the lower kept),
-- oldest first, at most HISTORY_DAYS of them.
local function sanitizeHistory(source)
    local byDay = {}
    if type(source) == "table" then
        for index = 1, #source do
            local entry = source[index]
            if type(entry) == "table" and type(entry.day) == "number" and entry.day >= 0
                and entry.day == math.floor(entry.day) and positive(entry.unit) then
                local kept = byDay[entry.day]
                if not kept or entry.unit < kept then
                    byDay[entry.day] = entry.unit
                end
            end
        end
    end
    local history = {}
    for day, unit in pairs(byDay) do
        history[#history + 1] = { day = day, unit = unit }
    end
    table.sort(history, function(a, b) return a.day < b.day end)
    while #history > Market.HISTORY_DAYS do
        table.remove(history, 1)
    end
    return history
end

-- A price entry keeps its listing (unit, auctions, quantity) only when
-- all three parts are sound, and its history either way. An entry with
-- neither a listing nor history is dropped. A save from before history
-- was kept seeds its one day from the listing it has.
local function sanitizePrice(entry)
    if type(entry) ~= "table" or not positive(entry.seen) then
        return nil
    end
    local listed = positive(entry.unit) and positive(entry.auctions)
        and entry.auctions == math.floor(entry.auctions)
    local history = sanitizeHistory(entry.history)
    if listed and #history == 0 and entry.history == nil then
        history = { { day = Market.Day(entry.seen), unit = entry.unit } }
    end
    if not listed and #history == 0 then
        return nil
    end
    local price = { seen = entry.seen, history = history }
    if listed then
        price.unit = entry.unit
        price.auctions = entry.auctions
        price.quantity = positive(entry.quantity) and entry.quantity == math.floor(entry.quantity)
            and entry.quantity or nil
    end
    return price
end

local function sanitizePrices(source)
    local prices = {}
    if type(source) == "table" then
        for itemID, entry in pairs(source) do
            if type(itemID) == "number" and itemID > 0 then
                local price = sanitizePrice(entry)
                if price then
                    prices[itemID] = price
                end
            end
        end
    end
    return prices
end

local function sanitizeEnchanters(source)
    local enchanters = {}
    if type(source) == "table" then
        for key, skill in pairs(source) do
            if type(key) == "string" and type(skill) == "number" and skill >= 0 then
                enchanters[key] = math.floor(skill)
            end
        end
    end
    return enchanters
end

-- Every tooltip line shows unless it was switched off, except the vendor
-- price: the game's own tooltip already has a "Sell Price" line, stack
-- total included, so Mehlo's repeats it only when switched on. The market
-- value line is off by default too: a new player sees one price (the
-- lowest buyout) and one advice line. A save that already holds a boolean
-- for it keeps that choice (sanitizeSettings only fills a missing or
-- non-boolean value). Keep shows by default because the verdict
-- replaces the advice line when it is on anyway; switching keep off
-- restores the plain advice line.
Market.LINE_DEFAULTS = { vendor = false, buyout = true, market = false, disenchant = true, advice = true, keep = true }

local function sanitizeSettings(source)
    local settings = type(source) == "table" and source or {}
    -- Saves written while the vendor line defaulted to on are switched
    -- off once; after that the player's own choice stands.
    if settings.vendorDefaultOff ~= true then
        settings.vendor = false
        settings.vendorDefaultOff = true
    end
    for _, key in ipairs(Market.LINES) do
        if type(settings[key]) ~= "boolean" then
            settings[key] = Market.LINE_DEFAULTS[key]
        end
    end
    return settings
end

-- A replicate time is kept only when it is a finite number; a string,
-- a nan or an infinity (a bad save) is repaired to nil.
local function sanitizeReplicateTime(value)
    if type(value) == "number" and value == value
        and value ~= math.huge and value ~= -math.huge then
        return value
    end
    return nil
end

-- Window placement is kept only when both anchors are one of the nine
-- anchor names and the offsets are finite numbers; anything else (a bad
-- save) is repaired to nil.
local ANCHOR_POINTS = {
    "TOPLEFT", "TOP", "TOPRIGHT",
    "LEFT", "CENTER", "RIGHT",
    "BOTTOMLEFT", "BOTTOM", "BOTTOMRIGHT",
}

local function sanitizeWindowPoint(source)
    if type(source) ~= "table" then
        return nil
    end
    local isAnchor = {}
    for _, name in ipairs(ANCHOR_POINTS) do
        isAnchor[name] = true
    end
    if not isAnchor[source.point] or not isAnchor[source.relPoint] then
        return nil
    end
    for _, key in ipairs({ "x", "y" }) do
        local value = source[key]
        if type(value) ~= "number" or value ~= value
            or value == math.huge or value == -math.huge then
            return nil
        end
    end
    return source
end

function Market.EnsureDB(db)
    if type(db) ~= "table" then
        db = {}
    end
    db.prices = sanitizePrices(db.prices)
    db.enchanters = sanitizeEnchanters(db.enchanters)
    db.settings = sanitizeSettings(db.settings)
    db.replicateRequested = sanitizeReplicateTime(db.replicateRequested)
    db.replicateDelivered = sanitizeReplicateTime(db.replicateDelivered)
    db.replicateCancelled = sanitizeReplicateTime(db.replicateCancelled)
    db.windowPoint = sanitizeWindowPoint(db.windowPoint)
    if type(db.version) ~= "number" then
        db.version = 1
    end
    return db
end

-- Rows are one auction each: itemID, stack count and the buyout price
-- for the whole stack. A row's unit price is buyout / count, kept as a
-- fraction (rounding happens only when money is rendered), and an
-- item's price is the lowest unit seen; rows without a buyout carry no
-- price signal at all and are skipped, auctions included.
function Market.UnitPricesFromRows(rows)
    local prices = {}
    if type(rows) ~= "table" then
        return prices
    end
    for index = 1, #rows do
        local row = rows[index]
        if type(row) == "table" and type(row.itemID) == "number" and row.itemID > 0
            and type(row.count) == "number" and row.count > 0
            and type(row.buyoutPrice) == "number" and row.buyoutPrice > 0 then
            local unit = row.buyoutPrice / row.count
            local entry = prices[row.itemID]
            if not entry then
                prices[row.itemID] = { unit = unit, auctions = 1, quantity = row.count }
            else
                if unit < entry.unit then
                    entry.unit = unit
                end
                entry.auctions = entry.auctions + 1
                entry.quantity = entry.quantity + row.count
            end
        end
    end
    return prices
end

-- Record a day's low in a history kept oldest first: a second scan of
-- the same day keeps the lower price wherever that day sits, a new day
-- goes in its place by date, and only the newest HISTORY_DAYS stay.
local function recordDay(history, day, unit)
    for index = 1, #history do
        if history[index].day == day then
            if unit < history[index].unit then
                history[index].unit = unit
            end
            return
        end
    end
    history[#history + 1] = { day = day, unit = unit }
    table.sort(history, function(a, b) return a.day < b.day end)
    while #history > Market.HISTORY_DAYS do
        table.remove(history, 1)
    end
end

-- A fresh scan replaces the listing of every item it covers and adds
-- the price to that item's history for today; everything else keeps its
-- old numbers and its old seen time. A completed scan (every replicated
-- row was readable, so it saw the whole market) is different: whatever
-- it did not see with a buyout is not on sale now, so its listing is
-- cleared while its history stays for the market value, and an entry
-- with no history left goes. A partial or cancelled scan may simply not
-- have reached the item's cheapest row yet, so when the stored listing
-- is recent and lower than the fresh unit price, the item is skipped
-- whole: its stored unit, seen, auctions and quantity stay and nothing
-- is recorded in its history.
function Market.MergePrices(db, fresh, now, complete)
    if type(db) ~= "table" or type(fresh) ~= "table" then
        return db
    end
    -- Counts merges this session (never saved), so an open window knows the
    -- prices changed even when a partial scan sets no delivery time.
    Market.revision = (Market.revision or 0) + 1
    if type(db.prices) ~= "table" then
        db.prices = {}
    end
    now = type(now) == "number" and now or 0
    if complete then
        for itemID, entry in pairs(db.prices) do
            local seen = fresh[itemID]
            if type(seen) ~= "table" or not positive(seen.unit) then
                entry.unit, entry.auctions, entry.quantity = nil, nil, nil
                if type(entry.history) ~= "table" or #entry.history == 0 then
                    db.prices[itemID] = nil
                end
            end
        end
    end
    for itemID, entry in pairs(fresh) do
        if type(entry) == "table" and positive(entry.unit) then
            local price = db.prices[itemID]
            -- A partial scan can miss the cheapest row; a recent stored
            -- price below the fresh one is the better evidence, so keep
            -- the stored entry untouched in every part.
            local keepStored = complete == false and type(price) == "table"
                and positive(price.unit)
                and type(price.seen) == "number"
                and now - price.seen <= Market.RECENT_SECONDS
                and price.unit < entry.unit
            if not keepStored then
                if type(price) ~= "table" then
                    price = { history = {} }
                    db.prices[itemID] = price
                end
                if type(price.history) ~= "table" then
                    price.history = {}
                end
                price.unit = entry.unit
                price.seen = now
                price.auctions = type(entry.auctions) == "number" and entry.auctions or 0
                price.quantity = type(entry.quantity) == "number" and entry.quantity or nil
                recordDay(price.history, Market.Day(now), entry.unit)
            end
        end
    end
    return db
end

-- The market value for an item: the median of its daily lowest prices
-- within the last HISTORY_DAYS, and how many days that rests on. nil
-- when no day in range has a price.
function Market.MarketValue(db, itemID, now)
    if type(db) ~= "table" or type(db.prices) ~= "table" or type(now) ~= "number" then
        return nil, 0
    end
    local entry = db.prices[itemID]
    if type(entry) ~= "table" or type(entry.history) ~= "table" then
        return nil, 0
    end
    -- One price per day, the lower if a day repeats, from today back
    -- through the window; a day after today is not counted.
    local today = Market.Day(now)
    local byDay = {}
    for index = 1, #entry.history do
        local day = entry.history[index]
        if type(day) == "table" and type(day.day) == "number" and positive(day.unit)
            and day.day <= today and today - day.day < Market.HISTORY_DAYS
            and (byDay[day.day] == nil or day.unit < byDay[day.day]) then
            byDay[day.day] = day.unit
        end
    end
    local units = {}
    for _, unit in pairs(byDay) do
        units[#units + 1] = unit
    end
    if #units == 0 then
        return nil, 0
    end
    table.sort(units)
    local middle = math.floor((#units + 1) / 2)
    local value
    if #units % 2 == 1 then
        value = units[middle]
    else
        value = (units[middle] + units[middle + 1]) / 2
    end
    return value, #units
end

-- The unit price for an item, but only while its entry is recent enough
-- to mean something; nil otherwise, so callers treat it as unknown.
function Market.RecentPrice(db, itemID, now)
    if type(db) ~= "table" or type(db.prices) ~= "table" or type(now) ~= "number" then
        return nil
    end
    local entry = db.prices[itemID]
    if type(entry) ~= "table" or type(entry.unit) ~= "number" or type(entry.seen) ~= "number" then
        return nil
    end
    if now - entry.seen > Market.RECENT_SECONDS then
        return nil
    end
    return entry.unit
end

-- Any character that ever logged in with a skill above zero counts, not
-- just the one at the keyboard.
function Market.HasEnchanter(db)
    if type(db) ~= "table" or type(db.enchanters) ~= "table" then
        return false
    end
    for _, skill in pairs(db.enchanters) do
        if type(skill) == "number" and skill > 0 then
            return true
        end
    end
    return false
end

-- True while a requested snapshot has not arrived yet, so the tooltip can
-- say prices are loading. The cooldown bound keeps a request that never
-- delivered from claiming "loading" forever.
function Market.SnapshotLoading(db, now)
    if type(db) ~= "table" or type(now) ~= "number" then
        return false
    end
    if type(db.replicateRequested) ~= "number" then
        return false
    end
    -- A cancelled request is not loading.
    if type(db.replicateCancelled) == "number" and db.replicateCancelled >= db.replicateRequested then
        return false
    end
    local age = now - db.replicateRequested
    if age < 0 or age >= Market.REPLICATE_COOLDOWN then
        return false
    end
    if type(db.replicateDelivered) == "number" and db.replicateDelivered >= db.replicateRequested then
        return false
    end
    return true
end

-- One line for the minimap addon compartment tooltip: whether prices are
-- still loading, how old the newest delivered snapshot is (the newest
-- delivery time is replicateDelivered), or how to get prices at all.
function Market.StatusText(db, now)
    if Market.SnapshotLoading(db, now) then
        return "Prices loading"
    end
    if type(db) == "table" and type(db.replicateDelivered) == "number" then
        local age = Market.AgeText(now, db.replicateDelivered)
        if type(age) == "string" then
            return "Prices from " .. age
        end
    end
    return "Click Scan prices at the auction house to load prices"
end

-- The enchanting skill stored under one character's UnitGUID, or nil
-- when that character has no entry at all.
function Market.SkillOf(db, guid)
    if type(db) ~= "table" or type(db.enchanters) ~= "table"
        or type(guid) ~= "string" then
        return nil
    end
    local skill = db.enchanters[guid]
    if type(skill) ~= "number" then
        return nil
    end
    return skill
end

-- Pure money text: whole copper split into gold, silver and copper,
-- rounded half up to the whole copper first, because a saved unit price
-- may keep a fraction. Gold keeps a zero silver ("2g 0s 3c"), plain
-- silver drops a zero copper.
function Market.MoneyText(copper)
    if type(copper) ~= "number" then
        return nil
    end
    if copper < 0 then
        copper = 0
    end
    copper = math.floor(copper + 0.5)
    local gold = math.floor(copper / 10000)
    local silver = math.floor((copper % 10000) / 100)
    local coins = copper % 100
    if gold > 0 then
        return gold .. "g " .. silver .. "s " .. coins .. "c"
    end
    if silver > 0 then
        if coins > 0 then
            return silver .. "s " .. coins .. "c"
        end
        return silver .. "s"
    end
    return coins .. "c"
end

-- How old a seen time reads: "just now", then minutes, hours, days.
function Market.AgeText(now, seen)
    if type(now) ~= "number" or type(seen) ~= "number" then
        return nil
    end
    local age = now - seen
    if age < 0 then
        age = 0
    end
    if age < 60 then
        return "just now"
    end
    if age < 3600 then
        return math.floor(age / 60) .. "m ago"
    end
    if age < 86400 then
        return math.floor(age / 3600) .. "h ago"
    end
    return math.floor(age / 86400) .. "d ago"
end

-- The faction auction houses keep 5 percent of a sale, so a buyout nets
-- the player 95 percent of its price. The disenchant value is cut too:
-- the materials only turn into gold by selling them at the auction
-- house. Advice compares what lands in the player's pocket, so it uses
-- the net auction price and the net disenchant value; the displayed
-- price lines stay raw. Deposits and neutral auction houses (a larger
-- cut) are not modeled.
local AUCTION_HOUSE_CUT_PERCENT = 5

local function netOfCut(copper)
    return math.floor(copper * (100 - AUCTION_HOUSE_CUT_PERCENT) / 100)
end

-- The advice for one item: the best of what is known, with the winning
-- value. Vendor is always in if its price is known, auction only when a
-- recent price was passed, disenchant only when canDisenchant. The
-- auction price is compared and returned as the net price after the
-- auction house cut, and so is the disenchant value, because the
-- materials are sold at the auction house. Ties prefer vendor (the
-- simplest move), then auction.
function Market.Advise(vendor, auction, disenchant, canDisenchant)
    if auction ~= nil then
        auction = netOfCut(auction)
    end
    if canDisenchant ~= true then
        disenchant = nil
    end
    if disenchant ~= nil then
        disenchant = netOfCut(disenchant)
    end
    if vendor ~= nil and (auction == nil or vendor >= auction)
        and (disenchant == nil or vendor >= disenchant) then
        return "vendor", vendor
    end
    if auction ~= nil and (disenchant == nil or auction >= disenchant) then
        return "auction", auction
    end
    if disenchant ~= nil then
        return "disenchant", disenchant
    end
    return nil, nil
end
