local ns = ...

-- MehloMarket loads into its own namespace, never the shared one, in
-- .toc order. Scan.lua wires its own event frame at load time, so
-- CreateFrame is stubbed the same way run.lua stubs it for MehloBags,
-- and what the frame registers is captured for the tests below.
local frameCalls = { events = {}, scripts = {} }
_G.CreateFrame = function()
    return {
        RegisterEvent = function(_, event)
            frameCalls.events[#frameCalls.events + 1] = event
        end,
        SetScript = function(_, script, handler)
            frameCalls.scripts[script] = handler
        end,
    }
end
_G.Enum = nil

local marketNs = {}
for _, file in ipairs({
    "MehloMarket/Data.lua",
    "MehloMarket/Disenchant.lua",
    "MehloMarket/Scan.lua",
    "MehloMarket/Tooltip.lua",
}) do
    local chunk = loadfile(file)
    assert(chunk, "cannot load " .. file)
    chunk("MehloMarket", marketNs)
end
local Market = marketNs.Market
local Disenchant = marketNs.Disenchant
local Tooltip = marketNs.Tooltip
local Scan = marketNs.Scan
assert(type(Market) == "table", "Data.lua did not define ns.Market")
assert(type(Disenchant) == "table", "Disenchant.lua did not define ns.Disenchant")
assert(type(Tooltip) == "table", "Tooltip.lua did not define ns.Tooltip")
assert(type(Scan) == "table", "Scan.lua did not define ns.Scan")

local replicateCalls = 0

-- Stub just the client globals the scanner reads, run fn, then put the
-- globals back so other tests see a clean world.
local function withClient(fn)
    local names = { "C_AuctionHouse", "GetProfessions", "GetProfessionInfo",
        "UnitGUID", "time", "MehloMarketDB" }
    local saved = {}
    for _, name in ipairs(names) do
        saved[name] = _G[name]
    end
    _G.UnitGUID = function() return "guid-me" end
    _G.time = function() return 500 end
    _G.GetProfessions = function() return 1, 2 end
    _G.GetProfessionInfo = function(index)
        if index == 2 then
            -- Name, icon, skill, _, _, _, skill line 333 is Enchanting.
            return "Enchanting", nil, 275, nil, nil, nil, 333
        end
        return "Mining", nil, 300, nil, nil, nil, 755
    end
    _G.C_AuctionHouse = {
        ReplicateItems = function() replicateCalls = replicateCalls + 1 end,
        GetNumReplicateItems = function() return 2 end,
        GetReplicateItemInfo = function(index)
            if index == 1 then
                return "Wool Cloth", "tex", 5, 0, false, 5, 0, 100, 10, 500,
                    nil, nil, nil, "owner", "owner", 0, 2589, true
            end
            return "Linen Cloth", "tex", 10, 1, false, 5, 0, 50, 5, nil,
                nil, nil, nil, "owner", "owner", 0, 2320, true
        end,
    }
    _G.MehloMarketDB = nil
    marketNs.db = nil
    local ok, err = pcall(fn)
    for _, name in ipairs(names) do
        _G[name] = saved[name]
    end
    assert(ok, err)
end

local tests = {}

function tests.UnitPricesTakeTheLowestBuyoutPerUnit(ns, assert_eq)
    local rows = {
        { itemID = 2589, count = 5, buyoutPrice = 500 },
        { itemID = 2589, count = 2, buyoutPrice = 150 },
        { itemID = 2589, count = 1, buyoutPrice = 1000 },
        { itemID = 2320, count = 10, buyoutPrice = 900 },
        { itemID = 6265, count = 3, buyoutPrice = nil },
        { itemID = 6265, count = 0, buyoutPrice = 100 },
    }
    local prices = Market.UnitPricesFromRows(rows)
    assert_eq(prices[2589].unit, 75, "lowest unit price wins, not first or last")
    assert_eq(prices[2589].auctions, 3, "every priced row counts as an auction")
    assert_eq(prices[2320].unit, 90, "second item priced on its own")
    assert_eq(prices[2320].auctions, 1, "its auction counted separately")
    assert_eq(prices[6265], nil, "rows without a buyout are skipped")
    assert_eq(next(Market.UnitPricesFromRows(nil)), nil, "no rows, no prices")
end

function tests.MergePricesReplacesFreshAndKeepsOld(ns, assert_eq)
    local db = Market.EnsureDB(nil)
    db.prices = {
        [2589] = { unit = 75, seen = 10, auctions = 3 },
        [2320] = { unit = 90, seen = 5, auctions = 1 },
    }
    local fresh = { [2589] = { unit = 80, auctions = 2 } }
    Market.MergePrices(db, fresh, 1000)
    assert_eq(db.prices[2589].unit, 80, "fresh scan replaces its own items")
    assert_eq(db.prices[2589].seen, 1000, "fresh items re-stamped")
    assert_eq(db.prices[2589].auctions, 2, "fresh auction count")
    assert_eq(db.prices[2320].unit, 90, "old items kept")
    assert_eq(db.prices[2320].seen, 5, "old items keep their seen time")
end

function tests.OutcomesForGreenLevelTwentyFiveArmor(ns, assert_eq)
    local outcomes = Disenchant.Outcomes(2, 25, false)
    assert_eq(#outcomes >= 3, true, "dust, essence and shard are all possible")
    local kinds = { dust = false, essence = false, shard = false }
    local chanceSum = 0
    for _, outcome in ipairs(outcomes) do
        chanceSum = chanceSum + outcome.chance
        assert_eq(type(outcome.minCount) == "number", true, "min count present")
        assert_eq(type(outcome.maxCount) == "number", true, "max count present")
        if outcome.itemID == 11137 then
            kinds.dust = true
        elseif outcome.itemID == 11134 or outcome.itemID == 11135 then
            kinds.essence = true
        elseif outcome.itemID == 11138 then
            kinds.shard = true
        end
    end
    assert_eq(kinds.dust, true, "vision dust possible at item level 25")
    assert_eq(kinds.essence, true, "mystic essence possible")
    assert_eq(kinds.shard, true, "small glowing shard possible")
    assert_eq(math.abs(chanceSum - 1) < 1e-9, true, "chances cover every outcome")
end

function tests.OutcomesEmptyForItemsThatCannotDisenchant(ns, assert_eq)
    assert_eq(#Disenchant.Outcomes(1, 25, false), 0, "white items give nothing")
    assert_eq(#Disenchant.Outcomes(0, 25, false), 0, "poor items give nothing")
    assert_eq(#Disenchant.Outcomes(nil, 25, false), 0, "unknown quality gives nothing")
    assert_eq(#Disenchant.Outcomes(2, 25, nil), 0, "non-equipment has no kind to work with")
end

function tests.ExpectedValueWeighsCountsAndChances(ns, assert_eq)
    local outcomes = {
        { itemID = 10940, chance = 0.5, minCount = 2, maxCount = 4 },
        { itemID = 10978, chance = 0.5, minCount = 1, maxCount = 1 },
    }
    local function priceOf(itemID)
        if itemID == 10940 then return 10 end
        if itemID == 10978 then return 100 end
        return nil
    end
    -- 0.5 * 3 dust * 10c + 0.5 * 1 shard * 100c.
    assert_eq(Disenchant.ExpectedValue(outcomes, priceOf), 65, "chance times average count times price")
    assert_eq(Disenchant.ExpectedValue(outcomes, function() return nil end), nil,
        "a material without a price leaves the estimate unknown")
    assert_eq(Disenchant.ExpectedValue({}, priceOf), nil, "no outcomes, no value")
end

function tests.AdvisePicksTheBestKnownOption(ns, assert_eq)
    local kind, value = Market.Advise(100, 200, nil, false)
    assert_eq(kind, "auction", "auction wins when it is highest")
    assert_eq(value, 200, "the winning value comes back")
    kind, value = Market.Advise(300, 200, nil, false)
    assert_eq(kind, "vendor", "vendor wins when it is highest")
    kind, value = Market.Advise(nil, nil, 250, true)
    assert_eq(kind, "disenchant", "disenchant wins when it is the only option")
    assert_eq(value, 250, "disenchant value comes back")
end

function tests.AdviseTiesPreferVendorThenAuction(ns, assert_eq)
    assert_eq(Market.Advise(100, 100, 50, true), "vendor", "vendor beats auction on a tie")
    assert_eq(Market.Advise(nil, 100, 100, true), "auction", "auction beats disenchant on a tie")
    assert_eq(Market.Advise(100, 100, 100, true), "vendor", "a three-way tie still goes to vendor")
    assert_eq(Market.Advise(nil, nil, 100, false), nil, "no enchanting, no disenchant advice")
    assert_eq(Market.Advise(nil, nil, nil, false), nil, "nothing known, no advice at all")
end

function tests.MoneyTextSpansAllCoins(ns, assert_eq)
    assert_eq(Market.MoneyText(0), "0c", "nothing is still an amount")
    assert_eq(Market.MoneyText(5), "5c", "copper only")
    assert_eq(Market.MoneyText(105), "1s 5c", "silver plus copper")
    assert_eq(Market.MoneyText(20003), "2g 0s 3c", "gold keeps a zero silver")
end

function tests.AgeTextBucketsTheTimeSince(ns, assert_eq)
    local now = 100000
    assert_eq(Market.AgeText(now, now - 30), "just now", "under a minute")
    assert_eq(Market.AgeText(now, now - 120), "2m ago", "minutes")
    assert_eq(Market.AgeText(now, now - 7200), "2h ago", "hours")
    assert_eq(Market.AgeText(now, now - 3 * 86400), "3d ago", "days")
end

-- A character with enchanting and prices for every material of a green
-- level 25 chest: the full four-line block, auction the best advice.
local function pricedDB(now)
    return {
        version = 1,
        prices = {
            [2589] = { unit = 200, seen = now - 7200, auctions = 3 },
            [11137] = { unit = 40, seen = now - 60, auctions = 2 },
            [11134] = { unit = 150, seen = now - 60, auctions = 1 },
            [11135] = { unit = 200, seen = now - 60, auctions = 1 },
            [11138] = { unit = 900, seen = now - 60, auctions = 1 },
        },
        enchanters = { ["guid-enchanter"] = 225 },
    }
end

function tests.MarketLinesDrawTheFullBlock(ns, assert_eq)
    local now = 100000
    local info = { vendor = 50, quality = 2, itemLevel = 25, equipLoc = "INVTYPE_CHEST" }
    local lines = Tooltip.MarketLines(pricedDB(now), 2589, info, now)
    assert_eq(#lines, 4, "vendor, auction, disenchant and advice")
    assert_eq(lines[1].text, "Vendor: 50c", "vendor line with plain money text")
    assert_eq(lines[2].text, "Auction: 2s (2h ago)", "auction line carries the age")
    -- 0.75*3.5*40 + 0.15*1.5*150 + 0.08*1*200 + 0.02*1*900 = 172.75.
    assert_eq(lines[3].text, "Disenchant: ~1s 72c", "expected disenchant value under a tilde")
    assert_eq(lines[4].text, "Mehlo: auction it", "auction beats vendor and disenchant here")
    assert_eq(lines[4].r, 1, "advice gold red")
    assert_eq(lines[4].g, 0.82, "advice gold green")
    assert_eq(lines[4].b, 0, "advice gold blue")
end

function tests.MarketLinesShowNothingWithoutPrices(ns, assert_eq)
    local now = 100000
    local info = { quality = 2, itemLevel = 25, equipLoc = "INVTYPE_CHEST" }
    assert_eq(#Tooltip.MarketLines(Market.EnsureDB(nil), 2589, info, now), 0,
        "no vendor and no auction price means no block")

    -- A price older than the recent window is as good as none, and the
    -- materials are unpriced on top, so only vendor advice is left.
    local stale = {
        version = 1,
        prices = {
            [2589] = { unit = 200, seen = now - Market.RECENT_SECONDS - 1, auctions = 3 },
        },
        enchanters = { ["guid-enchanter"] = 225 },
    }
    local lines = Tooltip.MarketLines(stale, 2589,
        { vendor = 50, quality = 2, itemLevel = 25, equipLoc = "INVTYPE_CHEST" }, now)
    assert_eq(#lines, 2, "vendor line and advice remain")
    assert_eq(lines[1].text, "Vendor: 50c", "vendor line kept")
    assert_eq(lines[2].text, "Mehlo: sell to vendor", "vendor is the only advice left")
end

function tests.MarketLinesSkipDisenchantWithoutSkillOrPrices(ns, assert_eq)
    local now = 100000
    local info = { vendor = 50, quality = 2, itemLevel = 25, equipLoc = "INVTYPE_CHEST" }

    -- Prices for the item but none for its materials.
    local noMaterials = pricedDB(now)
    noMaterials.prices[11137] = nil
    noMaterials.prices[11134] = nil
    noMaterials.prices[11135] = nil
    noMaterials.prices[11138] = nil
    local lines = Tooltip.MarketLines(noMaterials, 2589, info, now)
    assert_eq(#lines, 3, "vendor, auction and advice only")
    assert_eq(lines[2].text, "Auction: 2s (2h ago)", "auction line intact")

    -- Materials priced, but nobody enchants.
    local noEnchanter = pricedDB(now)
    noEnchanter.enchanters = { ["guid-enchanter"] = 0 }
    lines = Tooltip.MarketLines(noEnchanter, 2589, info, now)
    assert_eq(#lines, 3, "no enchanter, no disenchant line")
    for _, line in ipairs(lines) do
        assert_eq(string.find(line.text, "Disenchant", 1, true), nil,
            "no disenchant line anywhere in the block")
    end
end

function tests.ScanRegistersItsEvents(ns, assert_eq)
    assert_eq(type(frameCalls.scripts.OnEvent), "function", "the addon frame handles its own events")
    local registered = {}
    for _, event in ipairs(frameCalls.events) do
        registered[event] = true
    end
    for _, event in ipairs({
        "ADDON_LOADED", "PLAYER_LOGIN", "SKILL_LINES_CHANGED",
        "AUCTION_HOUSE_SHOW", "REPLICATE_ITEM_LIST_UPDATE",
    }) do
        assert_eq(registered[event], true, event .. " registered")
    end
end

function tests.LoginRecordsSkillAndReplicateMergesPrices(ns, assert_eq)
    withClient(function()
        -- ADDON_LOADED builds the saved db before anything else lands.
        frameCalls.scripts.OnEvent(nil, "ADDON_LOADED", "MehloMarket")
        assert_eq(type(_G.MehloMarketDB), "table", "ADDON_LOADED builds the db")

        frameCalls.scripts.OnEvent(nil, "PLAYER_LOGIN")
        assert_eq(_G.MehloMarketDB.enchanters["guid-me"], 275, "enchanting skill stored by guid")

        replicateCalls = 0
        frameCalls.scripts.OnEvent(nil, "AUCTION_HOUSE_SHOW")
        assert_eq(replicateCalls, 1, "the visit asked for a snapshot once")
        frameCalls.scripts.OnEvent(nil, "REPLICATE_ITEM_LIST_UPDATE")
        local price = _G.MehloMarketDB.prices[2589]
        assert_eq(price.unit, 100, "lowest buyout per unit stored")
        assert_eq(price.seen, 500, "entry stamped with the scan time")
        assert_eq(price.auctions, 1, "only priced rows count")
        assert_eq(_G.MehloMarketDB.prices[2320], nil, "rows without a buyout carry nothing")
    end)
end

function tests.NonEnchanterRecordsZero(ns, assert_eq)
    withClient(function()
        frameCalls.scripts.OnEvent(nil, "ADDON_LOADED", "MehloMarket")
        _G.GetProfessionInfo = function()
            return "Mining", nil, 300, nil, nil, nil, 755
        end
        frameCalls.scripts.OnEvent(nil, "SKILL_LINES_CHANGED")
        assert_eq(_G.MehloMarketDB.enchanters["guid-me"], 0, "no enchanting records skill zero")
        assert_eq(Market.HasEnchanter(_G.MehloMarketDB), false, "a zero skill advises nothing")
    end)
end

return tests
