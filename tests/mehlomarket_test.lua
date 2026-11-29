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
-- Settings.lua wires its own frame; a stub of its own keeps the scanner's
-- captured handler the one the tests fire.
do
    local scannerFrame = _G.CreateFrame
    _G.CreateFrame = function()
        return { RegisterEvent = function() end, SetScript = function() end }
    end
    local chunk = loadfile("MehloMarket/Settings.lua")
    assert(chunk, "cannot load MehloMarket/Settings.lua")
    chunk("MehloMarket", marketNs)
    _G.CreateFrame = scannerFrame
end
local Market = marketNs.Market
local Disenchant = marketNs.Disenchant
local Tooltip = marketNs.Tooltip
local Scan = marketNs.Scan
local Settings = marketNs.Settings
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

local DAY = 24 * 60 * 60

function tests.MergeRecordsADailyLowAndListing(ns, assert_eq)
    local db = Market.EnsureDB(nil)
    local fresh = Market.UnitPricesFromRows({
        { itemID = 2589, count = 20, buyoutPrice = 2000 },
        { itemID = 2589, count = 5, buyoutPrice = 400 },
    })
    assert_eq(fresh[2589].quantity, 25, "quantity sums the stacks")
    Market.MergePrices(db, fresh, 10 * DAY + 100)
    local entry = db.prices[2589]
    assert_eq(entry.unit, 80, "lowest unit")
    assert_eq(entry.quantity, 25, "listed quantity kept")
    assert_eq(#entry.history, 1, "one day recorded")
    assert_eq(entry.history[1].day, 10, "today")
    Market.MergePrices(db, { [2589] = { unit = 70, auctions = 1, quantity = 1 } }, 10 * DAY + 500)
    assert_eq(#entry.history, 1, "the same day stays one entry")
    assert_eq(entry.history[1].unit, 70, "and keeps the lower price")
    Market.MergePrices(db, { [2589] = { unit = 90, auctions = 1, quantity = 1 } }, 10 * DAY + 900)
    assert_eq(entry.history[1].unit, 70, "a higher price the same day does not raise it")
    for day = 11, 30 do
        Market.MergePrices(db, { [2589] = { unit = day, auctions = 1, quantity = 1 } }, day * DAY)
    end
    assert_eq(#entry.history, Market.HISTORY_DAYS, "only the newest days stay")
    assert_eq(entry.history[1].day, 17, "the oldest kept day")
    assert_eq(entry.history[#entry.history].day, 30, "the newest day last")
    -- A late delivery for an earlier day lands on that day, not as a new one.
    Market.MergePrices(db, { [2589] = { unit = 5, auctions = 1, quantity = 1 } }, 20 * DAY)
    assert_eq(#entry.history, Market.HISTORY_DAYS, "no duplicate day added")
    assert_eq(entry.history[4].day, 20, "day 20 in its place")
    assert_eq(entry.history[4].unit, 5, "with the lower price")
    -- A late delivery for a day not yet kept goes in by date, and the
    -- trim drops the oldest day.
    entry.history = { { day = 10, unit = 1 }, { day = 12, unit = 1 } }
    Market.MergePrices(db, { [2589] = { unit = 3, auctions = 1, quantity = 1 } }, 11 * DAY)
    assert_eq(entry.history[2].day, 11, "inserted by date")
end

function tests.CompleteScanKeepsHistoryAndClearsTheListing(ns, assert_eq)
    local db = Market.EnsureDB(nil)
    Market.MergePrices(db, { [2589] = { unit = 80, auctions = 2, quantity = 4 } }, 10 * DAY)
    db.prices[2320] = { unit = 90, seen = 5, auctions = 1 }
    Market.MergePrices(db, {}, 11 * DAY, true)
    local wool = db.prices[2589]
    assert_eq(wool.unit, nil, "not listed any more")
    assert_eq(wool.quantity, nil, "nothing listed")
    assert_eq(#wool.history, 1, "its history stays for the market value")
    assert_eq(db.prices[2320], nil, "an entry with no history goes")
end

function tests.MarketValueIsTheMedianDailyLow(ns, assert_eq)
    local now = 100 * DAY
    local db = Market.EnsureDB(nil)
    db.prices[1] = { seen = now, history = {
        { day = 80, unit = 1 }, { day = 97, unit = 30 }, { day = 98, unit = 10 }, { day = 100, unit = 20 },
    } }
    local value, days = Market.MarketValue(db, 1, now)
    assert_eq(value, 20, "median of 10, 20, 30; day 80 is out of range")
    assert_eq(days, 3, "three days count")
    db.prices[1].history[#db.prices[1].history + 1] = { day = 99, unit = 40 }
    value, days = Market.MarketValue(db, 1, now)
    assert_eq(value, 25, "an even count averages the middle two")
    assert_eq(days, 4, "four days")
    db.prices[1].history[#db.prices[1].history + 1] = { day = 99, unit = 50 }
    db.prices[1].history[#db.prices[1].history + 1] = { day = 105, unit = 1 }
    value, days = Market.MarketValue(db, 1, now)
    assert_eq(days, 4, "a repeated day counts once and a future day not at all")
    assert_eq(value, 25, "the median is unchanged")
    assert_eq(Market.MarketValue(db, 2, now), nil, "no entry, no value")
end

function tests.LoadRepairsPricesHistoryAndSettings(ns, assert_eq)
    local db = Market.EnsureDB({
        settings = { buyout = false, market = "no" },
        prices = {
            -- A save from before history: its listing seeds one day.
            [1] = { unit = 50, seen = 3 * DAY + 10, auctions = 2 },
            -- History only: kept without a listing.
            [2] = { seen = 5, history = { { day = 4, unit = 7 }, { day = 4, unit = 5 }, { day = -1, unit = 3 },
                { day = 2.5, unit = 3 }, { day = 3, unit = 0 / 0 }, "junk" } },
            -- A bad listing with history keeps the history.
            [3] = { unit = -1, seen = 5, auctions = 1, history = { { day = 1, unit = 9 } } },
            -- Nothing usable at all.
            [4] = { unit = math.huge, seen = 5, auctions = 1 },
            -- Fractional or infinite counts are not a sound listing.
            [6] = { unit = 50, seen = 5, auctions = 1.5, history = { { day = 1, unit = 9 } } },
            [7] = { unit = 50, seen = 5, auctions = math.huge, history = { { day = 1, unit = 9 } } },
            [5] = { unit = 50, seen = 5, auctions = 1, history = {} },
        },
    })
    db = Market.EnsureDB(db)
    assert_eq(db.prices[1].history[1].day, 3, "seeded from the old listing")
    assert_eq(db.prices[1].unit, 50, "the listing stays")
    assert_eq(#db.prices[2].history, 1, "bad days dropped, one day kept")
    assert_eq(db.prices[2].history[1].unit, 5, "a repeated day keeps the lower price")
    assert_eq(db.prices[2].unit, nil, "no listing")
    assert_eq(db.prices[3].unit, nil, "a bad listing is dropped")
    assert_eq(db.prices[3].history[1].unit, 9, "its history stays")
    assert_eq(db.prices[4], nil, "nothing usable, entry dropped")
    assert_eq(#db.prices[5].history, 0, "an empty history is not reseeded")
    assert_eq(db.prices[6].unit, nil, "a fractional auction count is no listing")
    assert_eq(db.prices[7].unit, nil, "an infinite auction count is no listing")
    assert_eq(db.settings.buyout, false, "a switched off line stays off")
    assert_eq(db.settings.market, true, "a junk value falls back to on")
    assert_eq(db.settings.vendor, false, "vendor defaults to off: the game shows its own sell price")
    -- A save written while vendor defaulted on is switched off once,
    -- then the player's choice stands across loads.
    local old = Market.EnsureDB({ settings = { vendor = true } })
    assert_eq(old.settings.vendor, false, "an old on-by-default vendor is switched off once")
    old.settings.vendor = true
    old = Market.EnsureDB(Market.EnsureDB(old))
    assert_eq(old.settings.vendor, true, "a vendor line switched on later stays on")
    assert_eq(db.settings.advice, true, "other lines default to on")
end

function tests.ReplicateHistorySurvivesTwoLoads(ns, assert_eq)
    withClient(function()
        _G.MehloMarketDB = nil
        marketNs.db = nil
        frameCalls.scripts.OnEvent(nil, "ADDON_LOADED", "MehloMarket")
        _G.C_AuctionHouse.GetNumReplicateItems = function() return 1 end
        _G.C_AuctionHouse.GetReplicateItemInfo = function(index)
            if index == 0 then
                return "Wool Cloth", "tex", 20, 1, false, 5, 0, 50, 5, 2000,
                    nil, nil, nil, "owner", "owner", 0, 2592, true
            end
            return nil
        end
        frameCalls.scripts.OnEvent(nil, "REPLICATE_ITEM_LIST_UPDATE")
        local db = Market.EnsureDB(Market.EnsureDB(_G.MehloMarketDB))
        local entry = db.prices[2592]
        assert_eq(entry.unit, 100, "unit survives")
        assert_eq(entry.quantity, 20, "quantity survives")
        assert_eq(#entry.history, 1, "history survives")
        assert_eq(Market.MarketValue(db, 2592, 500), 100, "and gives a market value")
    end)
end

function tests.MarketLinesShowValueConfidenceAndStacks(ns, assert_eq)
    local now = 100 * DAY
    local db = Market.EnsureDB(nil)
    db.prices[2589] = { unit = 80, seen = now - 7200, auctions = 3, quantity = 12, history = {
        { day = 98, unit = 100 }, { day = 99, unit = 120 }, { day = 100, unit = 80 } } }
    db.settings.vendor = true
    local info = { vendor = 10 }
    local lines = Tooltip.MarketLines(db, 2589, info, now, nil, nil, 20)
    assert_eq(lines[1].text, "Vendor: 10c each, 2s for 20", "vendor with the stack total")
    assert_eq(lines[2].text, "Lowest buyout: 80c each, 16s for 20 (2h ago, 12 listed)", "buyout, age and listed")
    assert_eq(lines[3].text, "Market value: 1s each, 20s for 20 (3 days)", "a confident market value")
    assert_eq(lines[3].g, 1, "reads plain")
    assert_eq(lines[4].text, "Mehlo: auction it", "advice")
    db.prices[2589].history = { { day = 100, unit = 80 } }
    lines = Tooltip.MarketLines(db, 2589, info, now)
    assert_eq(lines[3].text, "Market value: 80c (1 day, low confidence)", "one day is low confidence")
    assert_eq(lines[3].g, 0.6, "and reads grey")
end

function tests.MarketLinesFollowTheSettings(ns, assert_eq)
    local now = 100 * DAY
    local db = Market.EnsureDB(nil)
    db.prices[2589] = { unit = 80, seen = now - 60, auctions = 1, quantity = 1, history = { { day = 100, unit = 80 } } }
    db.settings.vendor = true
    db.settings.buyout = false
    db.settings.advice = false
    local lines = Tooltip.MarketLines(db, 2589, { vendor = 10 }, now)
    assert_eq(#lines, 2, "vendor and market value only")
    assert_eq(lines[1].text, "Vendor: 10c", "vendor")
    assert_eq(string.sub(lines[2].text, 1, 13), "Market value:", "market value")
    db.prices[2589].unit = nil
    lines = Tooltip.MarketLines(Market.EnsureDB({ prices = db.prices }), 2589, {}, now)
    assert_eq(#lines, 1, "a market value alone still makes a block")
    db = Market.EnsureDB(nil)
    lines = Tooltip.MarketLines(db, 2589, { vendor = 10 }, now)
    assert_eq(#lines, 0, "by default a vendor price alone adds nothing: the game shows it")
    db.prices[2589] = { unit = 80, seen = now - 60, auctions = 1, quantity = 1, history = { { day = 100, unit = 80 } } }
    db.settings.buyout = false
    db.settings.market = false
    lines = Tooltip.MarketLines(db, 2589, { vendor = 10 }, now)
    assert_eq(#lines, 1, "advice alone still shows when it compared a listing")
    assert_eq(lines[1].text, "Mehlo: auction it", "the advice")
end

function tests.SettingsPanelRegistersOneCheckboxPerLine(ns, assert_eq)
    local saved = _G.Settings
    local registered, boxes, added = {}, 0, false
    _G.Settings = {
        RegisterVerticalLayoutCategory = function(name) return { name = name } end,
        RegisterAddOnSetting = function(_, variable, key, tbl, varType, label, default)
            registered[#registered + 1] = { variable = variable, key = key, tbl = tbl,
                varType = varType, default = default }
            return {}
        end,
        CreateCheckbox = function() boxes = boxes + 1 end,
        RegisterAddOnCategory = function() added = true end,
    }
    marketNs.db = Market.EnsureDB(nil)
    local ok, err = pcall(Settings.RegisterCategory)
    _G.Settings = saved
    assert(ok, err)
    assert_eq(#registered, 5, "five settings")
    assert_eq(boxes, 5, "five checkboxes")
    assert_eq(added, true, "the category is added")
    assert_eq(registered[2].key, "buyout", "bound by key")
    assert_eq(registered[2].tbl, marketNs.db.settings, "into the saved settings")
    assert_eq(registered[2].variable, "MEHLOMARKET_SHOW_BUYOUT", "a prefixed variable")
    assert_eq(registered[2].default, true, "on by default")
    assert_eq(registered[1].default, false, "vendor off by default")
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
        settings = { vendor = true },
    }
end

function tests.MarketLinesDrawTheFullBlock(ns, assert_eq)
    local now = 100000
    local info = { vendor = 50, quality = 2, itemLevel = 25, equipLoc = "INVTYPE_CHEST" }
    local lines = Tooltip.MarketLines(pricedDB(now), 2589, info, now, "guid-enchanter")
    assert_eq(#lines, 4, "vendor, auction, disenchant and advice")
    assert_eq(lines[1].text, "Vendor: 50c", "vendor line with plain money text")
    assert_eq(lines[2].text, "Lowest buyout: 2s (2h ago)", "the lowest buyout carries the age")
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
        settings = { vendor = true },
    }
    local lines = Tooltip.MarketLines(stale, 2589,
        { vendor = 50, quality = 2, itemLevel = 25, equipLoc = "INVTYPE_CHEST" }, now)
    assert_eq(#lines, 3, "vendor, the old listing and advice")
    assert_eq(lines[1].text, "Vendor: 50c", "vendor line kept")
    assert_eq(lines[2].text, "Lowest buyout: 2s (3d ago, old)", "an old listing says so")
    assert_eq(lines[2].g, 0.6, "and reads grey")
    assert_eq(lines[3].text, "Mehlo: sell to vendor", "the old listing gives no advice")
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
    assert_eq(lines[2].text, "Lowest buyout: 2s (2h ago)", "the lowest buyout line intact")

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
        -- auction house visit inside 900 seconds of it asks for nothing
        -- once the snapshot it asked for has arrived.
        local now = { 500 }
        _G.time = function() return now[1] end
        replicateCalls = 0

        frameCalls.scripts.OnEvent(nil, "AUCTION_HOUSE_SHOW")
        assert_eq(replicateCalls, 1, "first visit asks for a snapshot")
        assert_eq(_G.MehloMarketDB.replicateRequested, 500, "request time remembered in the saved data")

        frameCalls.scripts.OnEvent(nil, "REPLICATE_ITEM_LIST_UPDATE")
        assert_eq(_G.MehloMarketDB.replicateDelivered, 500, "the snapshot's arrival is remembered")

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

function tests.LostSnapshotAsksAgainOnTheNextVisit(ns, assert_eq)
    withClient(function()
        frameCalls.scripts.OnEvent(nil, "ADDON_LOADED", "MehloMarket")
        -- The snapshot asked for at the first visit never arrives: the
        -- next visit must ask again rather than wait out the cooldown
        -- on a snapshot that never landed.
        local now = { 500 }
        _G.time = function() return now[1] end
        replicateCalls = 0

        frameCalls.scripts.OnEvent(nil, "AUCTION_HOUSE_SHOW")
        assert_eq(replicateCalls, 1, "first visit asks for a snapshot")

        now[1] = 600
        frameCalls.scripts.OnEvent(nil, "AUCTION_HOUSE_SHOW")
        assert_eq(replicateCalls, 2, "a lost snapshot asks again on the next visit")
        assert_eq(_G.MehloMarketDB.replicateRequested, 600, "the new request time is remembered")

        -- The snapshot finally lands; the cooldown then holds again.
        now[1] = 610
        frameCalls.scripts.OnEvent(nil, "REPLICATE_ITEM_LIST_UPDATE")
        assert_eq(_G.MehloMarketDB.replicateDelivered, 610, "the late snapshot is remembered")

        now[1] = 700
        frameCalls.scripts.OnEvent(nil, "AUCTION_HOUSE_SHOW")
        assert_eq(replicateCalls, 2, "a visit 90s after the delivery asks for nothing")
    end)
end

function tests.EmptyDeliveryIsNotADelivery(ns, assert_eq)
    withClient(function()
        frameCalls.scripts.OnEvent(nil, "ADDON_LOADED", "MehloMarket")
        local now = { 500 }
        _G.time = function() return now[1] end
        replicateCalls = 0

        frameCalls.scripts.OnEvent(nil, "AUCTION_HOUSE_SHOW")
        assert_eq(replicateCalls, 1, "the visit asked for a snapshot")

        -- An answer with no rows and no completeness is not a snapshot:
        -- it records no delivery, so the next visit asks again.
        _G.C_AuctionHouse.GetNumReplicateItems = function() return 0 end
        frameCalls.scripts.OnEvent(nil, "REPLICATE_ITEM_LIST_UPDATE")
        assert_eq(_G.MehloMarketDB.replicateDelivered, nil, "an empty answer records no delivery")

        now[1] = 600
        frameCalls.scripts.OnEvent(nil, "AUCTION_HOUSE_SHOW")
        assert_eq(replicateCalls, 2, "the next visit asks again after an empty answer")
    end)
end

function tests.ThinFirstWaveDoesNotStartTheWait(ns, assert_eq)
    withClient(function()
        frameCalls.scripts.OnEvent(nil, "ADDON_LOADED", "MehloMarket")
        local now = { 500 }
        _G.time = function() return now[1] end
        replicateCalls = 0

        frameCalls.scripts.OnEvent(nil, "AUCTION_HOUSE_SHOW")
        assert_eq(replicateCalls, 1, "the visit asked for a snapshot")

        -- Four rows claimed, only the first readable: the rest still
        -- carry an item id without all their info. The readable row's
        -- price still merges, but a wave this thin is no delivery.
        _G.C_AuctionHouse.GetNumReplicateItems = function() return 4 end
        _G.C_AuctionHouse.GetReplicateItemInfo = function(index)
            if index == 0 then
                return "Wool Cloth", "tex", 5, 0, false, 5, 0, 100, 10, 500,
                    nil, nil, nil, "owner", "owner", 0, 2589, true
            end
            return "Linen Cloth", "tex", 10, 1, false, 5, 0, 50, 5, nil,
                nil, nil, nil, "owner", "owner", 0, 2320, false
        end
        frameCalls.scripts.OnEvent(nil, "REPLICATE_ITEM_LIST_UPDATE")
        assert_eq(_G.MehloMarketDB.prices[2589].unit, 100, "the readable row's price merged")
        assert_eq(_G.MehloMarketDB.replicateDelivered, nil, "a thin first wave records no delivery")

        now[1] = 600
        frameCalls.scripts.OnEvent(nil, "AUCTION_HOUSE_SHOW")
        assert_eq(replicateCalls, 2, "a thin first wave asks again on the next visit")
        assert_eq(_G.MehloMarketDB.replicateRequested, 600, "the new request time is remembered")

        -- The rest of the snapshot lands with every row readable: now
        -- it counts as a delivery.
        now[1] = 610
        _G.C_AuctionHouse.GetReplicateItemInfo = function(index)
            if index == 0 then
                return "Wool Cloth", "tex", 5, 0, false, 5, 0, 100, 10, 500,
                    nil, nil, nil, "owner", "owner", 0, 2589, true
            end
            if index >= 1 and index <= 3 then
                return "Linen Cloth", "tex", 10, 1, false, 5, 0, 50, 5, nil,
                    nil, nil, nil, "owner", "owner", 0, 2320, true
            end
            return nil
        end
        frameCalls.scripts.OnEvent(nil, "REPLICATE_ITEM_LIST_UPDATE")
        assert_eq(_G.MehloMarketDB.replicateDelivered, 610, "the full snapshot is remembered")

        now[1] = 700
        frameCalls.scripts.OnEvent(nil, "AUCTION_HOUSE_SHOW")
        assert_eq(replicateCalls, 2, "a visit after the delivery asks for nothing")
    end)
end

function tests.HalfReadableCountsAsDelivered(ns, assert_eq)
    withClient(function()
        frameCalls.scripts.OnEvent(nil, "ADDON_LOADED", "MehloMarket")
        local now = { 500 }
        _G.time = function() return now[1] end
        replicateCalls = 0

        frameCalls.scripts.OnEvent(nil, "AUCTION_HOUSE_SHOW")
        assert_eq(replicateCalls, 1, "the visit asked for a snapshot")

        -- Four rows claimed, exactly half of them readable: that share
        -- counts as a delivery.
        _G.C_AuctionHouse.GetNumReplicateItems = function() return 4 end
        _G.C_AuctionHouse.GetReplicateItemInfo = function(index)
            if index == 0 or index == 1 then
                return "Wool Cloth", "tex", 5, 0, false, 5, 0, 100, 10, 500,
                    nil, nil, nil, "owner", "owner", 0, 2589, true
            end
            if index == 2 or index == 3 then
                return "Linen Cloth", "tex", 10, 1, false, 5, 0, 50, 5, nil,
                    nil, nil, nil, "owner", "owner", 0, 2320, false
            end
            return nil
        end
        frameCalls.scripts.OnEvent(nil, "REPLICATE_ITEM_LIST_UPDATE")
        assert_eq(_G.MehloMarketDB.replicateDelivered, 500,
            "half of the rows readable counts as delivered")
    end)
end

function tests.UnpricedHalfReadableCountsAsDelivered(ns, assert_eq)
    withClient(function()
        frameCalls.scripts.OnEvent(nil, "ADDON_LOADED", "MehloMarket")
        local now = { 500 }
        _G.time = function() return now[1] end
        replicateCalls = 0

        frameCalls.scripts.OnEvent(nil, "AUCTION_HOUSE_SHOW")
        assert_eq(replicateCalls, 1, "the visit asked for a snapshot")

        -- Four rows claimed, exactly half of them readable, and none of
        -- the readable ones carries a buyout: the delivery share counts
        -- readable rows whatever their price, so this still counts as a
        -- delivery even though no price merges.
        _G.C_AuctionHouse.GetNumReplicateItems = function() return 4 end
        _G.C_AuctionHouse.GetReplicateItemInfo = function(index)
            if index == 0 or index == 1 then
                return "Wool Cloth", "tex", 5, 0, false, 5, 0, 100, 10, nil,
                    nil, nil, nil, "owner", "owner", 0, 2589, true
            end
            if index == 2 or index == 3 then
                return "Linen Cloth", "tex", 10, 1, false, 5, 0, 50, 5, nil,
                    nil, nil, nil, "owner", "owner", 0, 2320, false
            end
            return nil
        end
        frameCalls.scripts.OnEvent(nil, "REPLICATE_ITEM_LIST_UPDATE")
        assert_eq(_G.MehloMarketDB.prices[2589], nil, "no readable row carried a buyout")
        assert_eq(_G.MehloMarketDB.prices[2320], nil, "a row without info prices nothing either")
        assert_eq(_G.MehloMarketDB.replicateDelivered, 500,
            "half of the rows readable counts as delivered without prices")

        now[1] = 600
        frameCalls.scripts.OnEvent(nil, "AUCTION_HOUSE_SHOW")
        assert_eq(replicateCalls, 1, "a delivery without prices still holds the wait")
    end)
end

function tests.ReadReplicateRowsReportsReadableAndTotal(ns, assert_eq)
    -- A direct call on a fake api: the third answer counts the readable
    -- rows, the fourth is the total the client claimed.
    local function row(itemID, hasAllInfo)
        return nil, nil, 1, nil, nil, nil, nil, nil, nil, nil,
            nil, nil, nil, nil, nil, nil, itemID, hasAllInfo
    end
    local api = {
        GetNumReplicateItems = function() return 3 end,
        GetReplicateItemInfo = function(index)
            if index == 0 then return row(2589, nil) end
            if index == 1 then return row(2320, false) end
            if index == 2 then return row(6265, true) end
            return nil
        end,
    }
    local rows, complete, readable, numItems = Scan.ReadReplicateRows(api)
    assert_eq(next(rows), nil, "no row carries a buyout here, so none is kept")
    assert_eq(complete, false, "one row still loading means the market was not fully seen")
    assert_eq(readable, 2, "a row with hasAllInfo nil reads, an explicit false does not")
    assert_eq(numItems, 3, "the total the client claimed")
end

function tests.OldSaveWithoutDeliveryAsksOnFirstVisit(ns, assert_eq)
    withClient(function()
        -- A save from before deliveries were counted keeps a request
        -- time but no delivery time: the first visit must ask again.
        _G.MehloMarketDB = { version = 1, replicateRequested = 450 }
        frameCalls.scripts.OnEvent(nil, "ADDON_LOADED", "MehloMarket")
        replicateCalls = 0

        frameCalls.scripts.OnEvent(nil, "AUCTION_HOUSE_SHOW")
        assert_eq(replicateCalls, 1, "a request without a delivery does not block the visit")
        assert_eq(_G.MehloMarketDB.replicateRequested, 500, "the visit stores the current time")
    end)
end

function tests.FutureRequestTimeDoesNotBlock(ns, assert_eq)
    withClient(function()
        -- A clock that moved back (or a bad save) can leave a request
        -- time later than now: such a time does not block the visit.
        _G.MehloMarketDB = { version = 1, replicateRequested = 5000, replicateDelivered = 5000 }
        frameCalls.scripts.OnEvent(nil, "ADDON_LOADED", "MehloMarket")
        replicateCalls = 0

        frameCalls.scripts.OnEvent(nil, "AUCTION_HOUSE_SHOW")
        assert_eq(replicateCalls, 1, "a request time later than now does not block")
        assert_eq(_G.MehloMarketDB.replicateRequested, 500, "the visit stores the current time")
    end)
end

function tests.ReplicateTimesSurviveTwoLoadsAndRepairJunk(ns, assert_eq)
    withClient(function()
        frameCalls.scripts.OnEvent(nil, "ADDON_LOADED", "MehloMarket")
        replicateCalls = 0
        frameCalls.scripts.OnEvent(nil, "AUCTION_HOUSE_SHOW")
        frameCalls.scripts.OnEvent(nil, "REPLICATE_ITEM_LIST_UPDATE")

        local db = Market.EnsureDB(Market.EnsureDB(_G.MehloMarketDB))
        assert_eq(db.replicateRequested, 500, "the request time survives two loads")
        assert_eq(db.replicateDelivered, 500, "the delivery time survives two loads")

        -- A string and a nan are junk: both repaired to nil, across two
        -- loads.
        db = Market.EnsureDB(Market.EnsureDB(
            { replicateRequested = "x", replicateDelivered = 0 / 0 }))
        assert_eq(db.replicateRequested, nil, "a string request time is dropped")
        assert_eq(db.replicateDelivered, nil, "a nan delivery time is dropped")

        -- Infinities are not finite numbers: repaired to nil too,
        -- across two loads.
        db = Market.EnsureDB(Market.EnsureDB(
            { replicateRequested = math.huge, replicateDelivered = -math.huge }))
        assert_eq(db.replicateRequested, nil, "an infinite request time is dropped")
        assert_eq(db.replicateDelivered, nil, "a negative infinite delivery time is dropped")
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
