local _, ns = ...

local Market = ns.Market

local Scan = {}
ns.Scan = Scan

local ADDON_NAME = "MehloMarket"

-- The Enchanting profession's skill line id; a character needs a skill
-- above zero on that line for disenchant advice to be on the table.
local ENCHANTING_SKILL_LINE = 333

-- One character's enchanting skill, 0 when they have none. GetProfessions
-- answers with a handful of profession indexes, primaries first, and
-- only the one whose skill line id is 333 is Enchanting (the skill is
-- GetProfessionInfo's third return).
local function enchantingSkill(api)
    if type(api.GetProfessions) ~= "function"
        or type(api.GetProfessionInfo) ~= "function" then
        return nil
    end
    local indexes = { api.GetProfessions() }
    for _, index in ipairs(indexes) do
        if type(index) == "number" then
            local _, _, skill, _, _, _, skillLine = api.GetProfessionInfo(index)
            if skillLine == ENCHANTING_SKILL_LINE then
                return type(skill) == "number" and skill or 0
            end
        end
    end
    return nil
end

-- Stamp the current character's enchanting skill, keyed by their GUID,
-- so any character's enchanting can answer the tooltip later.
function Scan.RecordEnchanting(db, api)
    if type(db) ~= "table" then
        return nil
    end
    local guid = api.UnitGUID and api.UnitGUID("player")
    if type(guid) ~= "string" then
        return nil
    end
    if type(db.enchanters) ~= "table" then
        db.enchanters = {}
    end
    local skill = enchantingSkill(api)
    db.enchanters[guid] = skill and skill > 0 and skill or 0
    return db.enchanters[guid]
end

-- Read every replicated row into plain { itemID, count, buyoutPrice }
-- records for the price builder. GetReplicateItemInfo returns a long
-- positional list; the parts that matter are count (3rd), the whole
-- stack's buyoutPrice (10th), itemID (17th) and hasAllInfo (18th). Rows
-- without all their info or without a positive buyout carry nothing.
-- The second answer says whether the snapshot is complete: that is only
-- true when numItems rows answered with an item id and all their info,
-- because one row still loading means the market was not fully seen.
-- The third answer is how many rows carried an item id without an
-- explicit hasAllInfo = false (the readable rows), and the fourth the
-- total the client claimed, so a caller can tell a full snapshot from
-- a thin first wave. The generated API docs do not say whether the
-- index starts at 0 or 1, so both ends are read and only answering
-- rows are counted.
function Scan.ReadReplicateRows(api)
    local rows = {}
    if type(api.GetNumReplicateItems) ~= "function"
        or type(api.GetReplicateItemInfo) ~= "function" then
        return rows, false
    end
    local numItems = api.GetNumReplicateItems() or 0
    local answered = 0
    local readable = 0
    for index = 0, numItems do
        local _, _, count, _, _, _, _, _, _, buyoutPrice,
            _, _, _, _, _, _, itemID, hasAllInfo = api.GetReplicateItemInfo(index)
        -- hasAllInfo is nilable in the API docs; only an explicit true
        -- counts the row as fully read.
        if type(itemID) == "number" and itemID > 0 and hasAllInfo == true then
            answered = answered + 1
        end
        -- The readable test mirrors the row-keeping branch below, minus
        -- the count and buyout checks: a readable row may still carry
        -- no price.
        if type(itemID) == "number" and itemID > 0 and hasAllInfo ~= false then
            readable = readable + 1
        end
        if type(itemID) == "number" and itemID > 0
            and type(count) == "number" and count > 0
            and type(buyoutPrice) == "number" and buyoutPrice > 0
            and hasAllInfo ~= false then
            rows[#rows + 1] = { itemID = itemID, count = count, buyoutPrice = buyoutPrice }
        end
    end
    return rows, numItems > 0 and answered >= numItems, readable, numItems
end

-- Globals are read lazily so loading this file never calls the client
-- API, and so tests can run before any of these exist.
local function buildApi()
    local auctionHouse = _G.C_AuctionHouse or {}
    return {
        ReplicateItems = auctionHouse.ReplicateItems,
        GetNumReplicateItems = auctionHouse.GetNumReplicateItems,
        GetReplicateItemInfo = auctionHouse.GetReplicateItemInfo,
        GetProfessions = _G.GetProfessions,
        GetProfessionInfo = _G.GetProfessionInfo,
        UnitGUID = _G.UnitGUID,
        time = _G.time,
    }
end

local function currentDB()
    if not ns.db then
        ns.db = Market.EnsureDB(_G.MehloMarketDB)
        _G.MehloMarketDB = ns.db
    end
    return ns.db
end

-- Opening the auction house asks Blizzard for a full price snapshot
-- (read only: nothing is bought, bid, posted or cancelled here), at
-- most once per cooldown, and only once the last request's snapshot
-- has arrived: a snapshot that never came must not block the next
-- visit. The update event later delivers the snapshot, possibly more
-- than once, and each delivery merges whatever priced rows it carries.
local function handleEvent(_, event, addonName)
    if event == "ADDON_LOADED" then
        if addonName == ADDON_NAME then
            currentDB()
        end
        return
    end
    if event == "AUCTION_HOUSE_SHOW" then
        local api = buildApi()
        if type(api.ReplicateItems) ~= "function" then
            return
        end
        local db = currentDB()
        local now = type(api.time) == "function" and api.time() or 0
        local last = db.replicateRequested
        -- The wait holds only while a snapshot that arrived is fresh:
        -- a request time later than now (a clock that moved back, or a
        -- bad save) does not block, and neither does a request whose
        -- snapshot never arrived.
        if type(last) == "number"
            and 0 <= now - last
            and now - last < Market.REPLICATE_COOLDOWN
            and type(db.replicateDelivered) == "number"
            and db.replicateDelivered >= last then
            return
        end
        api.ReplicateItems()
        db.replicateRequested = now
        return
    end
    if event == "REPLICATE_ITEM_LIST_UPDATE" then
        local api = buildApi()
        local rows, complete, readable, numItems = Scan.ReadReplicateRows(api)
        if #rows > 0 or complete then
            -- Whatever priced rows came back always merge; only a scan
            -- where every row was readable speaks for the whole market
            -- and may prune what it did not see, even when none of its
            -- rows carried a buyout.
            local now = type(api.time) == "function" and api.time() or 0
            Market.MergePrices(currentDB(), Market.UnitPricesFromRows(rows), now, complete)
            -- A snapshot counts as delivered only when it is complete
            -- or at least the delivered share of its rows were
            -- readable: deliveries arrive in waves, and a thin first
            -- wave must not start the wait.
            if complete
                or numItems > 0 and readable >= numItems * Market.DELIVERED_SHARE then
                currentDB().replicateDelivered = now
            end
        end
        return
    end
    if event == "PLAYER_LOGIN" or event == "SKILL_LINES_CHANGED" then
        Scan.RecordEnchanting(currentDB(), buildApi())
        return
    end
end

local REGISTERED_EVENTS = {
    "ADDON_LOADED",
    "PLAYER_LOGIN",
    "SKILL_LINES_CHANGED",
    "AUCTION_HOUSE_SHOW",
    "REPLICATE_ITEM_LIST_UPDATE",
}

local frame = CreateFrame("Frame")
for index = 1, #REGISTERED_EVENTS do
    frame:RegisterEvent(REGISTERED_EVENTS[index])
end
frame:SetScript("OnEvent", handleEvent)
