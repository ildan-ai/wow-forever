local _, ns = ...

local Market = {}
ns.Market = Market

-- MehloMarketDB looks like this once EnsureDB has repaired it:
--   { version = 1,
--     prices = { [itemID] = { unit = copper per item (lowest buyout per
--                              unit), seen = epoch seconds, auctions = how
--                              many priced rows the scan saw } },
--     enchanters = { [characterKey] = enchanting skill, 0 without },
--     replicateRequested = epoch seconds of the last ReplicateItems call }
-- Prices are read only: this addon never buys, bids, posts or cancels.

-- A price older than this no longer advises anything; the market moves
-- and an old lowest buyout can quietly become the new high one.
Market.RECENT_SECONDS = 3 * 24 * 60 * 60

-- Asking Blizzard for a full snapshot is only worth so often: a second
-- auction house visit inside this window reuses the last request.
Market.REPLICATE_COOLDOWN = 15 * 60

local function sanitizePrice(entry)
    if type(entry) ~= "table" then
        return nil
    end
    if type(entry.unit) ~= "number" or entry.unit <= 0
        or type(entry.seen) ~= "number"
        or type(entry.auctions) ~= "number" or entry.auctions < 1 then
        return nil
    end
    return { unit = entry.unit, seen = entry.seen, auctions = math.floor(entry.auctions) }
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

function Market.EnsureDB(db)
    if type(db) ~= "table" then
        db = {}
    end
    db.prices = sanitizePrices(db.prices)
    db.enchanters = sanitizeEnchanters(db.enchanters)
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
                prices[row.itemID] = { unit = unit, auctions = 1 }
            else
                if unit < entry.unit then
                    entry.unit = unit
                end
                entry.auctions = entry.auctions + 1
            end
        end
    end
    return prices
end

-- A fresh scan replaces the entries it covers outright; everything else
-- keeps its old numbers and its old seen time. A completed scan (every
-- replicated row was readable, so it saw the whole market) is
-- different: whatever it did not see with a buyout is not on sale now,
-- so those entries are dropped instead of kept.
function Market.MergePrices(db, fresh, now, complete)
    if type(db) ~= "table" or type(fresh) ~= "table" then
        return db
    end
    if type(db.prices) ~= "table" then
        db.prices = {}
    end
    if complete then
        for itemID in pairs(db.prices) do
            local entry = fresh[itemID]
            if type(entry) ~= "table" or type(entry.unit) ~= "number" or entry.unit <= 0 then
                db.prices[itemID] = nil
            end
        end
    end
    for itemID, entry in pairs(fresh) do
        if type(entry) == "table" and type(entry.unit) == "number" and entry.unit > 0 then
            db.prices[itemID] = {
                unit = entry.unit,
                seen = type(now) == "number" and now or 0,
                auctions = type(entry.auctions) == "number" and entry.auctions or 0,
            }
        end
    end
    return db
end

-- The unit price for an item, but only while its entry is recent enough
-- to mean something; nil otherwise, so callers treat it as unknown.
function Market.RecentPrice(db, itemID, now)
    if type(db) ~= "table" or type(db.prices) ~= "table" or type(now) ~= "number" then
        return nil
    end
    local entry = db.prices[itemID]
    if type(entry) ~= "table" or type(entry.unit) ~= "number" then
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

-- The advice for one item: the best of what is known, with the winning
-- value. Vendor is always in if its price is known, auction only when a
-- recent price was passed, disenchant only when canDisenchant. Ties
-- prefer vendor (the simplest move), then auction.
function Market.Advise(vendor, auction, disenchant, canDisenchant)
    if canDisenchant ~= true then
        disenchant = nil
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
