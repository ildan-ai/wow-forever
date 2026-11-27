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

function tests.UnitPricesKeepFractionsAndMoneyRoundsHalfUp(ns, assert_eq)
    -- A 3 copper buyout on a stack of two is 1.5 copper per item: the
    -- saved unit price keeps the fraction, only the display rounds.
    local prices = Market.UnitPricesFromRows({
        { itemID = 2589, count = 2, buyoutPrice = 3 },
    })
    assert_eq(prices[2589].unit, 1.5, "a buyout smaller than the stack keeps its fraction")
    assert_eq(Market.MoneyText(prices[2589].unit), "2c", "display rounds half up to whole copper")
    assert_eq(Market.MoneyText(2.5), "3c", "exactly half a copper rounds up")
    assert_eq(Market.MoneyText(2.4), "2c", "under half a copper rounds down")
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

function tests.CompleteScanDropsItemsItDidNotSee(ns, assert_eq)
    local db = Market.EnsureDB(nil)
    db.prices = {
        [2589] = { unit = 75, seen = 10, auctions = 3 },
        [2320] = { unit = 90, seen = 5, auctions = 1 },
    }
    -- The scan saw Wool Cloth but not Linen Cloth: linen is not on sale
    -- any more, so its entry goes.
    local fresh = { [2589] = { unit = 80, auctions = 2 } }
    Market.MergePrices(db, fresh, 1000, true)
    assert_eq(db.prices[2589].unit, 80, "seen item re-priced")
    assert_eq(db.prices[2589].seen, 1000, "seen item re-stamped")
    assert_eq(db.prices[2589].auctions, 2, "seen item keeps its fresh count")
    assert_eq(db.prices[2320], nil, "unseen item dropped from the list")
end

-- Collect the material ids of one outcome list, checking there are no
-- duplicates and exactly the expected materials came back.
local function assertMaterials(outcomes, ids, message, assert_eq)
    local set = {}
    for _, outcome in ipairs(outcomes) do
        assert_eq(set[outcome.itemID], nil, message .. " (no duplicate materials)")
        set[outcome.itemID] = true
    end
    for _, id in ipairs(ids) do
        assert_eq(set[id], true, message)
    end
    assert_eq(#outcomes, #ids, message)
end

function tests.ArmorBandEdgesFollowClassicLevels(ns, assert_eq)
    -- Level 20 armor: Strange Dust, Greater Magic, Small Glimmering;
    -- level 21 steps up to Soul Dust, Lesser Astral, Large Glimmering.
    assertMaterials(Disenchant.Outcomes(2, 20, false),
        { 10940, 10939, 10978 }, "level 20 armor band", assert_eq)
    assertMaterials(Disenchant.Outcomes(2, 21, false),
        { 11083, 10998, 11084 }, "level 21 armor band", assert_eq)
    -- Level 50: Dream Dust, Greater Nether, Small Brilliant; level 51
    -- steps up to Illusion Dust, Lesser Eternal, Large Brilliant.
    assertMaterials(Disenchant.Outcomes(2, 50, false),
        { 11176, 11175, 14343 }, "level 50 armor band", assert_eq)
    assertMaterials(Disenchant.Outcomes(2, 51, false),
        { 16204, 16202, 14344 }, "level 51 armor band", assert_eq)
end

function tests.WeaponBandsSwapDustAndEssenceWeights(ns, assert_eq)
    local byID = {}
    local sum = 0
    for _, outcome in ipairs(Disenchant.Outcomes(2, 25, true)) do
        byID[outcome.itemID] = outcome.chance
        sum = sum + outcome.chance
    end
    assert_eq(byID[11083], 0.20, "soul dust takes the small share on weapons")
    assert_eq(byID[10998], 0.75, "lesser astral takes the large share on weapons")
    assert_eq(byID[11084], 0.05, "large glimmering stays rare on weapons")
    assert_eq(math.abs(sum - 1) < 1e-9, true, "chances cover every outcome")
end

function tests.EveryBandSumsItsChancesToOne(ns, assert_eq)
    -- One sample level per band, plus a level past the last band to
    -- check the fallback answers too. A green band is always exactly
    -- dust, essence and shard.
    local samples = {
        { quality = 2, isWeapon = false, levels = { 1, 15, 20, 25, 30, 35, 40, 45, 50, 55, 60, 70 } },
        { quality = 2, isWeapon = true, levels = { 1, 15, 20, 25, 30, 35, 40, 45, 50, 55, 60 } },
        { quality = 3, isWeapon = false, levels = { 1, 20, 25, 30, 35, 40, 45, 50, 60 } },
        { quality = 4, isWeapon = false, levels = { 1, 30, 50, 55, 60 } },
    }
    for _, sample in ipairs(samples) do
        for _, level in ipairs(sample.levels) do
            local outcomes = Disenchant.Outcomes(sample.quality, level, sample.isWeapon)
            assert_eq(#outcomes > 0, true, "a band answers at level " .. level)
            if sample.quality == 2 then
                assert_eq(#outcomes, 3, "green band is dust, essence and shard")
            end
            local sum = 0
            for _, outcome in ipairs(outcomes) do
                sum = sum + outcome.chance
            end
            assert_eq(math.abs(sum - 1) < 1e-9, true,
                "chances sum to 1 at level " .. level)
        end
    end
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
            [11083] = { unit = 40, seen = now - 60, auctions = 2 },
            [10998] = { unit = 150, seen = now - 60, auctions = 1 },
            [11084] = { unit = 900, seen = now - 60, auctions = 1 },
        },
        enchanters = { ["guid-enchanter"] = 225 },
    }
end

function tests.MarketLinesDrawTheFullBlock(ns, assert_eq)
    local now = 100000
    local info = { vendor = 50, quality = 2, itemLevel = 25, equipLoc = "INVTYPE_CHEST" }
    local lines = Tooltip.MarketLines(pricedDB(now), 2589, info, now, "guid-enchanter")
    assert_eq(#lines, 4, "vendor, auction, disenchant and advice")
    assert_eq(lines[1].text, "Vendor: 50c", "vendor line with plain money text")
    assert_eq(lines[2].text, "Auction: 2s (2h ago)", "auction line carries the age")
    -- 0.75*3*40 + 0.20*1.5*150 + 0.05*1*900 = 180.
    assert_eq(lines[3].text, "Disenchant: ~1s 80c", "expected disenchant value under a tilde")
    assert_eq(lines[4].text, "Mehlo: auction it", "auction beats vendor and disenchant here")
    assert_eq(lines[4].r, 1, "advice gold red")
    assert_eq(lines[4].g, 0.82, "advice gold green")
    assert_eq(lines[4].b, 0, "advice gold blue")
end

function tests.DisenchantAdviceOnlyForTheCurrentCharacter(ns, assert_eq)
    local now = 100000
    local info = { vendor = 50, quality = 2, itemLevel = 25, equipLoc = "INVTYPE_CHEST" }

    -- Auction at 1s keeps disenchant (~1s 80c) the best move for the
    -- character at the keyboard.
    local mine = pricedDB(now)
    mine.prices[2589] = { unit = 100, seen = now - 60, auctions = 3 }
    local lines = Tooltip.MarketLines(mine, 2589, info, now, "guid-enchanter")
    assert_eq(#lines, 4, "vendor, auction, disenchant and advice")
    assert_eq(lines[3].text, "Disenchant: ~1s 80c", "own skill needs no tag")
    assert_eq(lines[4].text, "Mehlo: disenchant it", "own enchanting advises disenchant")

    -- The same numbers, but the enchanter is another character: the
    -- estimate stays, tagged, while the advice falls back to the market.
    local alt = pricedDB(now)
    alt.prices[2589] = { unit = 100, seen = now - 60, auctions = 3 }
    lines = Tooltip.MarketLines(alt, 2589, info, now, "guid-me")
    assert_eq(#lines, 4, "the alt's estimate line remains")
    assert_eq(lines[3].text, "Disenchant: ~1s 80c (alt)", "an alt's skill is tagged")
    assert_eq(lines[4].text, "Mehlo: auction it", "advice stays between vendor and auction")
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
    noMaterials.prices[11083] = nil
    noMaterials.prices[10998] = nil
    noMaterials.prices[11084] = nil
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

function tests.ScanMergesOnlyCompleteSnapshots(ns, assert_eq)
    withClient(function()
        frameCalls.scripts.OnEvent(nil, "ADDON_LOADED", "MehloMarket")
        local db = _G.MehloMarketDB
        db.prices = {
            [2589] = { unit = 75, seen = 10, auctions = 3 },
            [2320] = { unit = 90, seen = 20, auctions = 1 },
        }

        -- Zero rows read: not a market snapshot, nothing changes.
        _G.C_AuctionHouse.GetNumReplicateItems = function() return 0 end
        frameCalls.scripts.OnEvent(nil, "REPLICATE_ITEM_LIST_UPDATE")
        assert_eq(db.prices[2589].unit, 75, "empty scan left the old price")
        assert_eq(db.prices[2589].seen, 10, "empty scan left the old stamp")
        assert_eq(db.prices[2320].unit, 90, "empty scan removed nothing")

        -- A snapshot with rows speaks for the whole market: whatever it
        -- did not see with a buyout is off the list. The stub sees Wool
        -- Cloth only (the Linen row has no buyout).
        _G.C_AuctionHouse.GetNumReplicateItems = function() return 2 end
        frameCalls.scripts.OnEvent(nil, "REPLICATE_ITEM_LIST_UPDATE")
        assert_eq(db.prices[2589].unit, 100, "fresh lowest buyout stored")
        assert_eq(db.prices[2589].seen, 500, "fresh entry stamped with the scan time")
        assert_eq(db.prices[2320], nil, "item the scan did not see is dropped")
    end)
end

function tests.IncompleteScanMergesButPrunesNothing(ns, assert_eq)
    withClient(function()
        frameCalls.scripts.OnEvent(nil, "ADDON_LOADED", "MehloMarket")
        local db = _G.MehloMarketDB
        db.prices = {
            [2589] = { unit = 75, seen = 10, auctions = 3 },
            [2320] = { unit = 90, seen = 20, auctions = 1 },
        }

        -- The second row has no item info yet: the scan is incomplete,
        -- so it merges what it read but drops nothing it did not see.
        _G.C_AuctionHouse.GetReplicateItemInfo = function(index)
            if index == 1 then
                return "Wool Cloth", "tex", 5, 0, false, 5, 0, 100, 10, 500,
                    nil, nil, nil, "owner", "owner", 0, 2589, true
            end
            return nil
        end
        frameCalls.scripts.OnEvent(nil, "REPLICATE_ITEM_LIST_UPDATE")
        assert_eq(db.prices[2589].unit, 100, "read rows still merge")
        assert_eq(db.prices[2589].seen, 500, "read rows still restamp")
        assert_eq(db.prices[2320].unit, 90, "an unreadable row keeps the unseen price")
        assert_eq(db.prices[2320].seen, 20, "the kept entry keeps its own stamp")

        -- Every row readable now: the snapshot speaks for the whole
        -- market, and linen (no buyout in the stub) is off the list.
        _G.C_AuctionHouse.GetReplicateItemInfo = function(index)
            if index == 1 then
                return "Wool Cloth", "tex", 5, 0, false, 5, 0, 100, 10, 500,
                    nil, nil, nil, "owner", "owner", 0, 2589, true
            end
            return "Linen Cloth", "tex", 10, 1, false, 5, 0, 50, 5, nil,
                nil, nil, nil, "owner", "owner", 0, 2320, true
        end
        frameCalls.scripts.OnEvent(nil, "REPLICATE_ITEM_LIST_UPDATE")
        assert_eq(db.prices[2589].unit, 100, "a fully readable scan still re-prices")
        assert_eq(db.prices[2320], nil, "a fully readable scan still drops the unseen price")
    end)
end

function tests.ScanCompletenessHoldsForEitherIndexBase(ns, assert_eq)
    withClient(function()
        frameCalls.scripts.OnEvent(nil, "ADDON_LOADED", "MehloMarket")
        local db = _G.MehloMarketDB
        local function wool()
            return "Wool Cloth", "tex", 5, 0, false, 5, 0, 100, 10, 500,
                nil, nil, nil, "owner", "owner", 0, 2589, true
        end
        local function linenNoBuyout()
            return "Linen Cloth", "tex", 10, 1, false, 5, 0, 50, 5, nil,
                nil, nil, nil, "owner", "owner", 0, 2320, true
        end

        -- A client that numbers rows from 0: rows 0 and 1 answer, so the
        -- snapshot is complete and the unseen price is dropped.
        db.prices = { [7777] = { unit = 40, seen = 5, auctions = 1 } }
        _G.C_AuctionHouse.GetNumReplicateItems = function() return 2 end
        _G.C_AuctionHouse.GetReplicateItemInfo = function(index)
            if index == 0 then return wool() end
            if index == 1 then return linenNoBuyout() end
            return nil
        end
        frameCalls.scripts.OnEvent(nil, "REPLICATE_ITEM_LIST_UPDATE")
        assert_eq(db.prices[7777], nil, "a complete 0-based scan drops the unseen price")
        assert_eq(db.prices[2589].unit, 100, "the 0-based first row is read")

        -- A row with its item id but not all its info is still loading:
        -- the scan is incomplete and removes nothing.
        db.prices[7777] = { unit = 40, seen = 5, auctions = 1 }
        _G.C_AuctionHouse.GetReplicateItemInfo = function(index)
            if index == 0 then return wool() end
            if index == 1 then
                return "Linen Cloth", "tex", 10, 1, false, 5, 0, 50, 5, nil,
                    nil, nil, nil, "owner", "owner", 0, 2320, false
            end
            return nil
        end
        frameCalls.scripts.OnEvent(nil, "REPLICATE_ITEM_LIST_UPDATE")
        assert_eq(db.prices[7777].unit, 40, "a row still loading keeps the unseen price")

        -- hasAllInfo is nilable: a row without the flag is not proof the
        -- row was fully read, so nothing is pruned.
        _G.C_AuctionHouse.GetReplicateItemInfo = function(index)
            if index == 0 then return wool() end
            if index == 1 then
                return "Linen Cloth", "tex", 10, 1, false, 5, 0, 50, 5, nil,
                    nil, nil, nil, "owner", "owner", 0, 2320, nil
            end
            return nil
        end
        frameCalls.scripts.OnEvent(nil, "REPLICATE_ITEM_LIST_UPDATE")
        assert_eq(db.prices[7777].unit, 40, "a row without hasAllInfo keeps the unseen price")
    end)
end

function tests.CompleteScanWithoutBuyoutsStillPrunes(ns, assert_eq)
    withClient(function()
        frameCalls.scripts.OnEvent(nil, "ADDON_LOADED", "MehloMarket")
        local db = _G.MehloMarketDB
        db.prices = { [7777] = { unit = 40, seen = 5, auctions = 1 } }
        -- Both rows fully read, neither has a buyout: the market has no
        -- buyout for the saved item, so its old price goes.
        _G.C_AuctionHouse.GetNumReplicateItems = function() return 2 end
        _G.C_AuctionHouse.GetReplicateItemInfo = function(index)
            if index == 0 or index == 1 then
                return "Linen Cloth", "tex", 10, 1, false, 5, 0, 50, 5, nil,
                    nil, nil, nil, "owner", "owner", 0, 2320, true
            end
            return nil
        end
        frameCalls.scripts.OnEvent(nil, "REPLICATE_ITEM_LIST_UPDATE")
        assert_eq(db.prices[7777], nil, "a complete scan without buyouts drops the stale price")
    end)
end

function tests.ReplicateItemsWaitsOutTheCooldown(ns, assert_eq)
    withClient(function()
        frameCalls.scripts.OnEvent(nil, "ADDON_LOADED", "MehloMarket")
        -- Fake clock: the saved db holds the last request time, and an
        -- auction house visit inside 900 seconds of it asks for nothing.
        local now = { 500 }
        _G.time = function() return now[1] end
        replicateCalls = 0

        frameCalls.scripts.OnEvent(nil, "AUCTION_HOUSE_SHOW")
        assert_eq(replicateCalls, 1, "first visit asks for a snapshot")
        assert_eq(_G.MehloMarketDB.replicateRequested, 500, "request time remembered in the saved data")

        now[1] = 600
        frameCalls.scripts.OnEvent(nil, "AUCTION_HOUSE_SHOW")
        assert_eq(replicateCalls, 1, "a visit 100s later reuses the last request")

        now[1] = 1399
        frameCalls.scripts.OnEvent(nil, "AUCTION_HOUSE_SHOW")
        assert_eq(replicateCalls, 1, "899s after the request is still too soon")

        now[1] = 1400
        frameCalls.scripts.OnEvent(nil, "AUCTION_HOUSE_SHOW")
        assert_eq(replicateCalls, 2, "900s after the request the market is asked again")
        assert_eq(_G.MehloMarketDB.replicateRequested, 1400, "the new request time is remembered")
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
