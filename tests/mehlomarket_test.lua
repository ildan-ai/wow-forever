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
    "MehloMarket/Keep.lua",
    "MehloMarket/Paths.lua",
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
    Scan.ResetSession()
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

local function drain()
    for i = 1, 10000 do
        Scan.Tick()
        if Scan.session.phase ~= "reading" then
            return
        end
    end
    error("reader never finished")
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
    assert_eq(db.settings.market, false, "a junk value falls back to the default, off")
    assert_eq(Market.EnsureDB(nil).settings.market, false, "a new save has the market line off")
    assert_eq(Market.EnsureDB({ settings = { market = true } }).settings.market, true,
        "an existing saved choice is kept")
    assert_eq(Market.EnsureDB(Market.EnsureDB({ settings = { market = true } })).settings.market, true,
        "the saved choice survives two loads")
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
        Scan.Click()
        frameCalls.scripts.OnEvent(nil, "REPLICATE_ITEM_LIST_UPDATE")
        drain()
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
    db.settings.market = true
    local info = { vendor = 10 }
    local lines = Tooltip.MarketLines(db, 2589, info, now, nil, nil, 20)
    assert_eq(lines[1].text, "Vendor: 10c each, 2s for 20", "vendor with the stack total")
    assert_eq(lines[2].text, "Lowest buyout: 80c each, 16s for 20 (2h ago)", "buyout and age")
    assert_eq(lines[3].text, "Market value: 1s each, 20s for 20", "a confident market value reads without a suffix")
    assert_eq(lines[3].g, 1, "reads plain")
    assert_eq(lines[4].text, "Mehlo: auction it", "advice")
    db.prices[2589].history = { { day = 100, unit = 80 } }
    lines = Tooltip.MarketLines(db, 2589, info, now)
    assert_eq(lines[3].text, "Market value: 80c (1 day of data)", "one day of data says so")
    assert_eq(lines[3].g, 0.6, "and reads grey")
    db.prices[2589].history = { { day = 99, unit = 90 }, { day = 100, unit = 80 } }
    lines = Tooltip.MarketLines(db, 2589, info, now)
    assert_eq(lines[3].text, "Market value: 85c (2 days of data)", "two days average the middle two")
    assert_eq(lines[3].g, 0.6, "and still reads grey")
end

function tests.MarketLinesFollowTheSettings(ns, assert_eq)
    local now = 100 * DAY
    local db = Market.EnsureDB(nil)
    db.prices[2589] = { unit = 80, seen = now - 60, auctions = 1, quantity = 1, history = { { day = 100, unit = 80 } } }
    db.settings.vendor = true
    db.settings.market = true
    db.settings.buyout = false
    db.settings.advice = false
    local lines = Tooltip.MarketLines(db, 2589, { vendor = 10 }, now)
    assert_eq(#lines, 2, "vendor and market value only")
    assert_eq(lines[1].text, "Vendor: 10c", "vendor")
    assert_eq(string.sub(lines[2].text, 1, 13), "Market value:", "market value")
    db.prices[2589].unit = nil
    lines = Tooltip.MarketLines(Market.EnsureDB({ prices = db.prices, settings = { market = true } }), 2589, {}, now)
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
    assert_eq(#registered, 6, "six settings")
    assert_eq(boxes, 6, "six checkboxes")
    assert_eq(added, true, "the category is added")
    assert_eq(registered[2].key, "buyout", "bound by key")
    assert_eq(registered[2].tbl, marketNs.db.settings, "into the saved settings")
    assert_eq(registered[2].variable, "MEHLOMARKET_SHOW_BUYOUT", "a prefixed variable")
    assert_eq(registered[2].default, true, "on by default")
    assert_eq(registered[1].default, false, "vendor off by default")
    assert_eq(registered[3].default, false, "market value off by default")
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
    assert_eq(value, 190, "the winning value is the net price after the cut")
    kind, value = Market.Advise(300, 200, nil, false)
    assert_eq(kind, "vendor", "vendor wins when it is highest")
    kind, value = Market.Advise(nil, nil, 250, true)
    assert_eq(kind, "disenchant", "disenchant wins when it is the only option")
    assert_eq(value, 237, "disenchant value comes back net of the cut")
end

function tests.AdviseTiesPreferVendorThenAuction(ns, assert_eq)
    assert_eq(Market.Advise(100, 100, 50, true), "vendor", "vendor beats auction on a tie")
    assert_eq(Market.Advise(nil, 100, 95, true), "auction", "auction beats disenchant on a tie")
    assert_eq(Market.Advise(100, 100, 100, true), "vendor", "a three-way tie still goes to vendor")
    assert_eq(Market.Advise(nil, nil, 100, false), nil, "no enchanting, no disenchant advice")
    assert_eq(Market.Advise(nil, nil, nil, false), nil, "nothing known, no advice at all")
end

function tests.AdviseCountsTheAuctionHouseCut(ns, assert_eq)
    local kind, value = Market.Advise(200, 203, nil, false)
    assert_eq(kind, "vendor", "a 203 buyout nets 192, below a 200 vendor price")
    assert_eq(value, 200, "the vendor price is the winning value")
    kind, value = Market.Advise(200, 220, nil, false)
    assert_eq(kind, "auction", "a 220 buyout nets 209, above a 200 vendor price")
    assert_eq(value, 209, "the net price after the cut comes back")
    assert_eq(Market.Advise(nil, 100, 110, true), "disenchant", "a 100 buyout nets 95, below a 110 disenchant value that nets 104")
    assert_eq(Market.Advise(100, 105, 50, true), "vendor", "a 105 buyout nets 99, below a 100 vendor price")
end

function tests.AdviseDisenchantBeatsAuctionOnlyBeforeTheCut_Auction100Disenchant98(ns, assert_eq)
    local kind, value = Market.Advise(nil, 100, 98, true)
    assert_eq(kind, "auction", "a 98 disenchant value nets 93, below the 95 net of a 100 buyout")
    assert_eq(value, 95, "the net auction price comes back")
    kind, value = Market.Advise(90, nil, 94, true)
    assert_eq(kind, "vendor", "a 94 disenchant value nets 89, below a 90 vendor price")
    assert_eq(value, 90, "the vendor price is not cut")
    kind, value = Market.Advise(nil, 100, 101, true)
    assert_eq(kind, "auction", "a 101 disenchant value nets 95, a tie with the 95 net buyout, and ties prefer auction")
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

function tests.OutcomesEmptyForItemsMadeByEnchanting(ns, assert_eq)
    for _, id in ipairs({ 11287, 11288, 11289, 217287, 247789 }) do
        assert_eq(#Disenchant.Outcomes(2, 25, true, id), 0,
            "enchanter-made id " .. tostring(id) .. " gives nothing")
    end
    assert_eq(Disenchant.IsEnchanterMade(11288), true, "Greater Magic Wand is pinned")
    assert_eq(Disenchant.IsEnchanterMade(2589), false, "an ordinary item is not")
    assert_eq(Disenchant.IsEnchanterMade(nil), false, "no id is not")
    assert_eq(#Disenchant.Outcomes(2, 25, true, 2589) > 0, true,
        "an ordinary green wand still disenchants")
    assert_eq(#Disenchant.Outcomes(2, 25, true) > 0, true,
        "the three argument form is unchanged")
end

function tests.EnchantingRecipeOutputsAreEnchanterMade(ns, assert_eq)
    local count = 0
    for _, entry in ipairs(marketNs.Paths.entries) do
        if entry.prof == "Enchanting" then
            count = count + 1
            assert_eq(Disenchant.IsEnchanterMade(entry.out), true,
                "Enchanting output " .. tostring(entry.recipe) .. " is enchanter-made")
        end
    end
    assert_eq(count > 0, true, "Paths has Enchanting entries")
end

function tests.NoDisenchantEstimateOrAdviceForEnchanterMadeWands(ns, assert_eq)
    local now = 100000
    local info = { vendor = 50, quality = 2, itemLevel = 25, equipLoc = "INVTYPE_WEAPON" }
    for _, id in ipairs({ 11288, 11289, 217287, 247789 }) do
        local db = pricedDB(now)
        db.prices[id] = { unit = 100, seen = now - 60, auctions = 3 }
        local lines = Tooltip.MarketLines(db, id, info, now, "guid-enchanter")
        for _, line in ipairs(lines) do
            assert_eq(string.find(line.text, "isenchant", 1, true), nil,
                "no disenchant text for " .. tostring(id))
        end
        assert_eq(#lines > 0, true,
            "the vendor and auction lines remain for " .. tostring(id))
    end

    -- Control: with these numbers disenchant is the best move -- the
    -- weapon level 25 band at the db's prices values ~1s 80c against an
    -- auction of 1s, so the ordinary wand still gets the disenchant
    -- advice.
    local db = pricedDB(now)
    db.prices[2590] = { unit = 100, seen = now - 60, auctions = 3 }
    local lines = Tooltip.MarketLines(db, 2590, info, now, "guid-enchanter")
    assert_eq(lines[#lines].text, "Mehlo: disenchant it",
        "an ordinary green wand of the same level still advises disenchant")
end

function tests.NoDisenchantEstimateForEnchanterMadeItemOnAnAlt(ns, assert_eq)
    local now = 100000
    local info = { vendor = 50, quality = 2, itemLevel = 25, equipLoc = "INVTYPE_WEAPON" }
    local db = pricedDB(now)
    db.prices[11288] = { unit = 100, seen = now - 60, auctions = 3 }
    local lines = Tooltip.MarketLines(db, 11288, info, now, "guid-me")
    for _, line in ipairs(lines) do
        assert_eq(string.find(line.text, "isenchant", 1, true), nil,
            "no disenchant estimate for the alt either")
    end
    assert_eq(#lines > 0, true, "the vendor and auction lines remain")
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
        "AUCTION_HOUSE_CLOSED",
    }) do
        assert_eq(registered[event], true, event .. " registered")
    end
end

function tests.AuctionHouseShowAsksForNothing(ns, assert_eq)
    withClient(function()
        frameCalls.scripts.OnEvent(nil, "ADDON_LOADED", "MehloMarket")
        replicateCalls = 0
        frameCalls.scripts.OnEvent(nil, "AUCTION_HOUSE_SHOW")
        assert_eq(replicateCalls, 0, "AUCTION_HOUSE_SHOW asks for nothing on its own")
    end)
end

function tests.LoginRecordsSkillAndReplicateMergesPrices(ns, assert_eq)
    withClient(function()
        -- ADDON_LOADED builds the saved db before anything else lands.
        frameCalls.scripts.OnEvent(nil, "ADDON_LOADED", "MehloMarket")
        assert_eq(type(_G.MehloMarketDB), "table", "ADDON_LOADED builds the db")

        frameCalls.scripts.OnEvent(nil, "PLAYER_LOGIN")
        assert_eq(_G.MehloMarketDB.enchanters["guid-me"], 275, "enchanting skill stored by guid")

        replicateCalls = 0
        Scan.Click()
        assert_eq(replicateCalls, 1, "the click asked for a snapshot once")
        frameCalls.scripts.OnEvent(nil, "REPLICATE_ITEM_LIST_UPDATE")
        drain()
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
        Scan.Click()
        _G.C_AuctionHouse.GetNumReplicateItems = function() return 0 end
        frameCalls.scripts.OnEvent(nil, "REPLICATE_ITEM_LIST_UPDATE")
        drain()
        assert_eq(db.prices[2589].unit, 75, "empty scan left the old price")
        assert_eq(db.prices[2589].seen, 10, "empty scan left the old stamp")
        assert_eq(db.prices[2320].unit, 90, "empty scan removed nothing")

        -- A snapshot with rows speaks for the whole market: whatever it
        -- did not see with a buyout is off the list. The stub sees Wool
        -- Cloth only (the Linen row has no buyout).
        _G.C_AuctionHouse.GetNumReplicateItems = function() return 2 end
        frameCalls.scripts.OnEvent(nil, "REPLICATE_ITEM_LIST_UPDATE")
        drain()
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
        local now = { 500 }
        _G.time = function() return now[1] end

        -- The second row has no item info yet: the scan is incomplete,
        -- so it merges what it read but drops nothing it did not see.
        Scan.Click()
        _G.C_AuctionHouse.GetReplicateItemInfo = function(index)
            if index == 1 then
                return "Wool Cloth", "tex", 5, 0, false, 5, 0, 100, 10, 500,
                    nil, nil, nil, "owner", "owner", 0, 2589, true
            end
            return nil
        end
        frameCalls.scripts.OnEvent(nil, "REPLICATE_ITEM_LIST_UPDATE")
        drain()
        assert_eq(db.prices[2589].unit, 100, "read rows still merge")
        assert_eq(db.prices[2589].seen, 500, "read rows still restamp")
        assert_eq(db.prices[2320].unit, 90, "an unreadable row keeps the unseen price")
        assert_eq(db.prices[2320].seen, 20, "the kept entry keeps its own stamp")

        -- Every row readable now: the snapshot speaks for the whole
        -- market, and linen (no buyout in the stub) is off the list.
        frameCalls.scripts.OnEvent(nil, "AUCTION_HOUSE_CLOSED")
        now[1] = 1400
        Scan.Click()
        _G.C_AuctionHouse.GetReplicateItemInfo = function(index)
            if index == 1 then
                return "Wool Cloth", "tex", 5, 0, false, 5, 0, 100, 10, 500,
                    nil, nil, nil, "owner", "owner", 0, 2589, true
            end
            return "Linen Cloth", "tex", 10, 1, false, 5, 0, 50, 5, nil,
                nil, nil, nil, "owner", "owner", 0, 2320, true
        end
        frameCalls.scripts.OnEvent(nil, "REPLICATE_ITEM_LIST_UPDATE")
        drain()
        assert_eq(db.prices[2589].unit, 100, "a fully readable scan still re-prices")
        assert_eq(db.prices[2320], nil, "a fully readable scan still drops the unseen price")
    end)
end

function tests.ScanCompletenessHoldsForEitherIndexBase(ns, assert_eq)
    withClient(function()
        frameCalls.scripts.OnEvent(nil, "ADDON_LOADED", "MehloMarket")
        local db = _G.MehloMarketDB
        local now = { 500 }
        _G.time = function() return now[1] end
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
        Scan.Click()
        frameCalls.scripts.OnEvent(nil, "REPLICATE_ITEM_LIST_UPDATE")
        drain()
        assert_eq(db.prices[7777], nil, "a complete 0-based scan drops the unseen price")
        assert_eq(db.prices[2589].unit, 100, "the 0-based first row is read")

        -- A row with its item id but not all its info is still loading:
        -- the scan is incomplete and removes nothing.
        frameCalls.scripts.OnEvent(nil, "AUCTION_HOUSE_CLOSED")
        now[1] = 1400
        Scan.Click()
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
        drain()
        assert_eq(db.prices[7777].unit, 40, "a row still loading keeps the unseen price")

        -- hasAllInfo is nilable: a row without the flag is not proof the
        -- row was fully read, so nothing is pruned.
        frameCalls.scripts.OnEvent(nil, "AUCTION_HOUSE_CLOSED")
        now[1] = 2300
        Scan.Click()
        _G.C_AuctionHouse.GetReplicateItemInfo = function(index)
            if index == 0 then return wool() end
            if index == 1 then
                return "Linen Cloth", "tex", 10, 1, false, 5, 0, 50, 5, nil,
                    nil, nil, nil, "owner", "owner", 0, 2320, nil
            end
            return nil
        end
        frameCalls.scripts.OnEvent(nil, "REPLICATE_ITEM_LIST_UPDATE")
        drain()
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
        Scan.Click()
        frameCalls.scripts.OnEvent(nil, "REPLICATE_ITEM_LIST_UPDATE")
        drain()
        assert_eq(db.prices[7777], nil, "a complete scan without buyouts drops the stale price")
    end)
end

function tests.ReplicateItemsWaitsOutTheCooldown(ns, assert_eq)
    withClient(function()
        frameCalls.scripts.OnEvent(nil, "ADDON_LOADED", "MehloMarket")
        -- Fake clock: the saved db holds the last request time, and a
        -- click inside 900 seconds of it asks for nothing once the
        -- snapshot it asked for has arrived.
        local now = { 500 }
        _G.time = function() return now[1] end
        replicateCalls = 0

        Scan.Click()
        assert_eq(replicateCalls, 1, "first click asks for a snapshot")
        assert_eq(_G.MehloMarketDB.replicateRequested, 500, "request time remembered in the saved data")

        frameCalls.scripts.OnEvent(nil, "REPLICATE_ITEM_LIST_UPDATE")
        drain()
        assert_eq(_G.MehloMarketDB.replicateDelivered, 500, "the snapshot's arrival is remembered")

        now[1] = 600
        Scan.Click()
        assert_eq(replicateCalls, 1, "a click 100s later reuses the last request")

        now[1] = 1399
        Scan.Click()
        assert_eq(replicateCalls, 1, "899s after the request is still too soon")

        now[1] = 1400
        Scan.Click()
        assert_eq(replicateCalls, 2, "900s after the request the market is asked again")
        assert_eq(_G.MehloMarketDB.replicateRequested, 1400, "the new request time is remembered")
    end)
end

function tests.LostSnapshotWaitsOutCooldown(ns, assert_eq)
    withClient(function()
        frameCalls.scripts.OnEvent(nil, "ADDON_LOADED", "MehloMarket")
        -- The client allows one ReplicateItems request per cooldown
        -- window regardless of delivery, so a lost snapshot does not
        -- trigger a new request until the cooldown expires.
        local now = { 500 }
        _G.time = function() return now[1] end
        replicateCalls = 0

        Scan.Click()
        assert_eq(replicateCalls, 1, "first click asks for a snapshot")

        now[1] = 600
        frameCalls.scripts.OnEvent(nil, "AUCTION_HOUSE_CLOSED")
        Scan.Click()
        -- Inside the cooldown (only 100s since the request): no new call.
        assert_eq(replicateCalls, 1, "a click inside the cooldown does not ask again")
        assert_eq(_G.MehloMarketDB.replicateRequested, 500, "the request time stays unchanged")

        -- The snapshot lands late, after the auction house closed and the
        -- refused click started no scan: nothing is listening, so it
        -- records no delivery.
        now[1] = 610
        frameCalls.scripts.OnEvent(nil, "REPLICATE_ITEM_LIST_UPDATE")
        drain()
        assert_eq(_G.MehloMarketDB.replicateDelivered, nil, "a list with no scan running is not recorded")

        now[1] = 700
        Scan.Click()
        assert_eq(replicateCalls, 1, "a click inside the cooldown asks for nothing")
    end)
end

function tests.EmptyDeliveryIsNotADelivery(ns, assert_eq)
    withClient(function()
        frameCalls.scripts.OnEvent(nil, "ADDON_LOADED", "MehloMarket")
        local now = { 500 }
        _G.time = function() return now[1] end
        replicateCalls = 0

        Scan.Click()
        assert_eq(replicateCalls, 1, "the click asked for a snapshot")

        -- An answer with no rows and no completeness is not a snapshot:
        -- it records no delivery.
        _G.C_AuctionHouse.GetNumReplicateItems = function() return 0 end
        frameCalls.scripts.OnEvent(nil, "REPLICATE_ITEM_LIST_UPDATE")
        drain()
        assert_eq(_G.MehloMarketDB.replicateDelivered, nil, "an empty answer records no delivery")

        now[1] = 600
        frameCalls.scripts.OnEvent(nil, "AUCTION_HOUSE_CLOSED")
        Scan.Click()
        -- Inside the cooldown (100s since the request): no new call,
        -- even though no delivery was recorded.
        assert_eq(replicateCalls, 1, "a click inside the cooldown does not ask again")
    end)
end

function tests.ThinFirstWaveDoesNotStartTheWait(ns, assert_eq)
    withClient(function()
        frameCalls.scripts.OnEvent(nil, "ADDON_LOADED", "MehloMarket")
        local now = { 500 }
        _G.time = function() return now[1] end
        replicateCalls = 0

        Scan.Click()
        assert_eq(replicateCalls, 1, "the click asked for a snapshot")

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
        drain()
        assert_eq(_G.MehloMarketDB.prices[2589].unit, 100, "the readable row's price merged")
        assert_eq(_G.MehloMarketDB.replicateDelivered, nil, "a thin first wave records no delivery")

        now[1] = 600
        frameCalls.scripts.OnEvent(nil, "AUCTION_HOUSE_CLOSED")
        Scan.Click()
        -- Inside the cooldown (100s since the request): no new call,
        -- even though the thin wave was no delivery.
        assert_eq(replicateCalls, 1, "a click inside the cooldown does not ask again")
        assert_eq(_G.MehloMarketDB.replicateRequested, 500, "the request time stays unchanged")

        -- The rest of the snapshot lands with every row readable, but the
        -- auction house closed and the refused click started no scan, so
        -- nothing reads it.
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
        drain()
        assert_eq(_G.MehloMarketDB.replicateDelivered, nil, "a list with no scan running is not recorded")

        now[1] = 700
        Scan.Click()
        assert_eq(replicateCalls, 1, "a click inside the cooldown asks for nothing")
    end)
end

function tests.HalfReadableCountsAsDelivered(ns, assert_eq)
    withClient(function()
        frameCalls.scripts.OnEvent(nil, "ADDON_LOADED", "MehloMarket")
        local now = { 500 }
        _G.time = function() return now[1] end
        replicateCalls = 0

        Scan.Click()
        assert_eq(replicateCalls, 1, "the click asked for a snapshot")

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
        drain()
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

        Scan.Click()
        assert_eq(replicateCalls, 1, "the click asked for a snapshot")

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
        drain()
        assert_eq(_G.MehloMarketDB.prices[2589], nil, "no readable row carried a buyout")
        assert_eq(_G.MehloMarketDB.prices[2320], nil, "a row without info prices nothing either")
        assert_eq(_G.MehloMarketDB.replicateDelivered, 500,
            "half of the rows readable counts as delivered without prices")

        now[1] = 600
        Scan.Click()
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
        -- time but no delivery time.  The cooldown holds from
        -- replicateRequested whether or not a snapshot delivered, so
        -- the old request must be >= 900s old for a new click to ask.
        _G.MehloMarketDB = { version = 1, replicateRequested = 500 - Market.REPLICATE_COOLDOWN }
        frameCalls.scripts.OnEvent(nil, "ADDON_LOADED", "MehloMarket")
        replicateCalls = 0

        Scan.Click()
        assert_eq(replicateCalls, 1, "an expired request without a delivery does not block the click")
        assert_eq(_G.MehloMarketDB.replicateRequested, 500, "the click stores the current time")
    end)
end

function tests.FutureRequestTimeDoesNotBlock(ns, assert_eq)
    withClient(function()
        -- A clock that moved back (or a bad save) can leave a request
        -- time later than now: such a time does not block the click.
        _G.MehloMarketDB = { version = 1, replicateRequested = 5000, replicateDelivered = 5000 }
        frameCalls.scripts.OnEvent(nil, "ADDON_LOADED", "MehloMarket")
        replicateCalls = 0

        Scan.Click()
        assert_eq(replicateCalls, 1, "a request time later than now does not block")
        assert_eq(_G.MehloMarketDB.replicateRequested, 500, "the click stores the current time")
    end)
end

function tests.ReplicateTimesSurviveTwoLoadsAndRepairJunk(ns, assert_eq)
    withClient(function()
        frameCalls.scripts.OnEvent(nil, "ADDON_LOADED", "MehloMarket")
        replicateCalls = 0
        Scan.Click()
        frameCalls.scripts.OnEvent(nil, "REPLICATE_ITEM_LIST_UPDATE")
        drain()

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

-- The bind labels the tests share: which tooltip texts mean bound, and
-- the "binds when equipped" line that means unbound.
local bindLabels = {
    bound = {
        ["Soulbound"] = true,
        ["Binds to account"] = true,
        ["Bind on Pickup"] = true,
    },
    equip = "Binds when equipped",
}

function tests.BindStateReadsABindLine(ns, assert_eq)
    local lines = { { leftText = "Soulbound" } }
    assert_eq(Tooltip.BindState(lines, bindLabels, nil), "bound",
        "a bound label line is bound even with no slot answer")
    assert_eq(Tooltip.BindState({ { leftText = "Bind on Pickup" }, { leftText = "junk" } },
        bindLabels, nil), "bound", "a bind line anywhere in the tooltip wins")
    assert_eq(Tooltip.BindState({ { leftText = "Binds to account" } }, bindLabels, false),
        "bound", "the tooltip outweighs the slot answer")
end

function tests.BindStateTrustsTheSlotAnswer(ns, assert_eq)
    assert_eq(Tooltip.BindState({ { leftText = "junk" } }, bindLabels, true), "bound",
        "a slot the game says is bound is bound")
    assert_eq(Tooltip.BindState({ { leftText = "junk" } }, bindLabels, false), "unbound",
        "a slot the game says is free is unbound")
end

function tests.BindStateReadsAnEquipLineAsUnbound(ns, assert_eq)
    local lines = { { leftText = "Binds when equipped" } }
    assert_eq(Tooltip.BindState(lines, bindLabels, nil), "unbound",
        "the binds-when-equipped line means unbound")
    assert_eq(Tooltip.BindState(
        { { leftText = "junk" }, { leftText = "Binds when equipped" } }, bindLabels, nil),
        "unbound", "the equip line counts wherever it sits")
end

function tests.BindStateReadsAPlainTooltipAsUnbound(ns, assert_eq)
    -- A readable tooltip with no bind line at all: the item is not bound.
    assert_eq(Tooltip.BindState({ { leftText = "Wool Cloth" }, { leftText = "junk" } },
        bindLabels, nil), "unbound", "no bind line in a readable tooltip is unbound")
end

function tests.BindStateStaysUnknownWithoutReadableLines(ns, assert_eq)
    assert_eq(Tooltip.BindState(nil, bindLabels, nil), "unknown", "no lines at all")
    assert_eq(Tooltip.BindState("junk", bindLabels, nil), "unknown", "lines not a table")
    assert_eq(Tooltip.BindState({}, bindLabels, nil), "unknown", "an empty tooltip")
    assert_eq(Tooltip.BindState({ { }, "junk" }, bindLabels, nil), "unknown",
        "entries without a string leftText say nothing")
end

function tests.AllowancesOpenOnlyForUnbound(ns, assert_eq)
    local unbound = Tooltip.Allowances("unbound")
    assert_eq(unbound.auction, true, "an unbound item can be auctioned")
    assert_eq(unbound.altDisenchant, true, "an unbound item can be disenchanted by an alt")
    assert_eq(Tooltip.Allowances("bound").auction, false, "a bound item cannot be auctioned")
    assert_eq(Tooltip.Allowances("bound").altDisenchant, false,
        "a bound item cannot be disenchanted by an alt")
    assert_eq(Tooltip.Allowances("unknown").auction, false, "unknown holds nothing open")
    assert_eq(Tooltip.Allowances("unknown").altDisenchant, false, "unknown holds nothing open")
    assert_eq(Tooltip.Allowances(nil).auction, false, "no answer holds nothing open")
    assert_eq(Tooltip.Allowances("junk").altDisenchant, false, "a junk answer holds nothing open")
end

function tests.SnapshotLoadingHoldsOnlyWithinTheCooldown(ns, assert_eq)
    -- A request made 100s ago, inside the 900s cooldown, with nothing
    -- delivered yet: the snapshot is still on its way.
    assert_eq(Market.SnapshotLoading(
        { replicateRequested = 400, replicateDelivered = nil }, 500), true,
        "an undelivered request inside the cooldown is loading")
    assert_eq(Market.SnapshotLoading(
        { replicateRequested = 400, replicateDelivered = "junk" }, 500), true,
        "a junk delivery is no delivery")

    assert_eq(Market.SnapshotLoading(
        { replicateRequested = 400, replicateDelivered = 400 }, 500), false,
        "a delivered snapshot is not loading")
    assert_eq(Market.SnapshotLoading(
        { replicateRequested = 400, replicateDelivered = 450 }, 500), false,
        "a delivery after the request is not loading")
    assert_eq(Market.SnapshotLoading(
        { replicateRequested = 400, replicateDelivered = 399 }, 500), true,
        "a delivery before the request is not a delivery")
    assert_eq(Market.SnapshotLoading(
        { replicateRequested = 500, replicateDelivered = nil }, 1399), true,
        "899s after the request is still loading")
    assert_eq(Market.SnapshotLoading(
        { replicateRequested = 400, replicateDelivered = nil }, 1400), false,
        "past the cooldown the wait is over")
    assert_eq(Market.SnapshotLoading(
        { replicateRequested = 600, replicateDelivered = nil }, 500), false,
        "a request in the future is not loading")
    assert_eq(Market.SnapshotLoading({ replicateRequested = 400 }, 500), true,
        "a missing delivery field is as good as not delivered")
    assert_eq(Market.SnapshotLoading(nil, 500), false, "no db at all")
    assert_eq(Market.SnapshotLoading("junk", 500), false, "db not a table")
    assert_eq(Market.SnapshotLoading({}, 500), false, "no request recorded")
    assert_eq(Market.SnapshotLoading({ replicateRequested = "junk" }, 500), false,
        "a junk request time is not loading")
    assert_eq(Market.SnapshotLoading({ replicateRequested = 400 }, nil), false,
        "no time known")
end

function tests.MarketLinesNeverAdviseAuctionOnBoundOrUnknown(ns, assert_eq)
    local now = 100000
    local info = { vendor = 50, quality = 2, itemLevel = 25, equipLoc = "INVTYPE_CHEST" }

    -- Scan every line's text for the needle in plain mode.
    local function anyLine(lines, needle)
        for _, line in ipairs(lines) do
            if string.find(line.text, needle, 1, true) then
                return true
            end
        end
        return false
    end

    -- Unbound: nothing is restricted, so the advice and the alt's tagged
    -- disenchant line both show, exactly as they did without opts.
    local unbound = Tooltip.MarketLines(pricedDB(now), 2589, info, now,
        "guid-me", nil, nil, { bind = "unbound" })
    assert_eq(anyLine(unbound, "Mehlo: auction it"), true, "an unbound item is still advised to auction")
    assert_eq(anyLine(unbound, "Disenchant: ~1s 80c (alt)"), true,
        "an unbound item keeps the alt's tagged disenchant line")

    -- Bound: no auction advice and no alt disenchant; vendor is all
    -- that is left.
    local bound = Tooltip.MarketLines(pricedDB(now), 2589, info, now,
        "guid-me", nil, nil, { bind = "bound" })
    assert_eq(anyLine(bound, "auction it"), false, "a bound item is never advised to auction")
    assert_eq(anyLine(bound, "(alt)"), false, "a bound item is never disenchanted by an alt")
    assert_eq(bound[#bound].text, "Mehlo: sell to vendor", "vendor is the only advice left")

    -- Unknown: held as tightly as bound.
    local unknown = Tooltip.MarketLines(pricedDB(now), 2589, info, now,
        "guid-me", nil, nil, { bind = "unknown" })
    assert_eq(anyLine(unknown, "auction it"), false, "an unknown bind is never advised to auction")
    assert_eq(anyLine(unknown, "(alt)"), false, "an unknown bind is never disenchanted by an alt")
    assert_eq(unknown[#unknown].text, "Mehlo: sell to vendor", "vendor is the only advice left")

    -- Bound, but the enchanter is the character at the keyboard: the
    -- own-skill estimate stays, untagged, and no auction advice shows.
    local ownBound = Tooltip.MarketLines(pricedDB(now), 2589, info, now,
        "guid-enchanter", nil, nil, { bind = "bound" })
    assert_eq(anyLine(ownBound, "Disenchant: ~1s 80c"), true, "the own skill keeps its estimate")
    assert_eq(anyLine(ownBound, "(alt)"), false, "the own estimate carries no alt tag")
    assert_eq(anyLine(ownBound, "auction it"), false, "still no auction advice")

    -- Bound, own enchanter, auction at 1s: disenchant beats the vendor,
    -- so the advice lands on disenchant rather than vendor.
    local db = pricedDB(now)
    db.prices[2589] = { unit = 100, seen = now - 60, auctions = 3 }
    local disenchant = Tooltip.MarketLines(db, 2589, info, now,
        "guid-enchanter", nil, nil, { bind = "bound" })
    assert_eq(disenchant[#disenchant].text, "Mehlo: disenchant it",
        "a bound item can still be advised to disenchant")
end

function tests.MarketLinesCarryLeftAndRightForMoney(ns, assert_eq)
    local now = 100 * DAY
    local db = Market.EnsureDB(nil)
    db.prices[2589] = { unit = 80, seen = now - 7200, auctions = 3, quantity = 1500, history = {
        { day = 98, unit = 100 }, { day = 99, unit = 120 }, { day = 100, unit = 80 } } }
    db.settings.vendor = true
    db.settings.market = true
    local info = { vendor = 10 }
    local opts = { numberText = function(n) return "N" .. n end }

    -- With a numberText the money splits off the label: the left keeps
    -- the words, the right keeps the coins.
    local lines = Tooltip.MarketLines(db, 2589, info, now, nil, nil, 1, opts)
    assert_eq(lines[1].left, "Vendor:", "the vendor label sits on the left")
    assert_eq(lines[1].right, "10c", "the vendor money sits on the right")
    assert_eq(lines[2].left, "Lowest buyout (2h ago):",
        "the buyout label carries the age only")
    assert_eq(lines[2].right, "80c", "the buyout money sits on the right")
    assert_eq(lines[2].text, "Lowest buyout: 80c (2h ago)",
        "the legacy text still reads as one string")
    assert_eq(lines[3].left, "Market value:", "a confident market value label has no suffix")
    assert_eq(lines[3].right, "1s", "the market value money sits on the right")
    assert_eq(lines[4].text, "Mehlo: auction it", "the advice line")
    assert_eq(lines[4].right, nil, "advice carries no money, so no right")

    -- A stack under the mouse keeps the split: per-item price and stack
    -- total share the right side, formatted through numberText.
    lines = Tooltip.MarketLines(db, 2589, info, now, nil, nil, 20, opts)
    assert_eq(lines[1].left, "Vendor:", "the vendor label stands alone with a stack")
    assert_eq(lines[1].right, "10c each, 2s for N20", "the stack total rides the right too")

    -- A listing price of zero or nothing is no money line: whatever the
    -- block still shows, no line grows a right.
    for _, case in ipairs({ { name = "zero", unit = 0 }, { name = "missing", unit = nil } }) do
        local bare = Market.EnsureDB(nil)
        bare.prices[2589] = { unit = case.unit, seen = now - 7200, auctions = 3, quantity = 1500 }
        bare.settings.vendor = true
        local bareLines = Tooltip.MarketLines(bare, 2589, {}, now, nil, nil, 1, opts)
        for _, line in ipairs(bareLines) do
            assert_eq(line.right, nil, "no money line for a " .. case.name .. " listing price")
        end
    end
end

function tests.MarketLinesShowPricesLoadingOnlyWhileASnapshotLoads(ns, assert_eq)
    local now = 100 * DAY
    local info = { vendor = 10 }

    -- No prices and no loading flag: the block stays empty, with or
    -- without opts at all.
    local db = Market.EnsureDB(nil)
    assert_eq(#Tooltip.MarketLines(db, 2589, info, now, nil, nil, nil, nil), 0,
        "opts nil, no lines")
    assert_eq(#Tooltip.MarketLines(db, 2589, info, now, nil, nil, nil,
        { loading = false }), 0, "loading false, no lines")

    -- While the snapshot loads the market answers nothing yet, so the
    -- block says so in grey instead of showing a market value.
    local lines = Tooltip.MarketLines(db, 2589, info, now, nil, nil, nil,
        { loading = true })
    assert_eq(#lines, 1, "loading, exactly one line")
    assert_eq(lines[1].text, "Prices loading", "the loading line")
    assert_eq(lines[1].r, 0.6, "loading grey red")
    assert_eq(lines[1].g, 0.6, "loading grey green")
    assert_eq(lines[1].b, 0.6, "loading grey blue")

    -- The vendor price comes from the tooltip, not the snapshot, so it
    -- still shows above the loading line when it is switched on.
    db.settings.vendor = true
    lines = Tooltip.MarketLines(db, 2589, info, now, nil, nil, nil,
        { loading = true })
    assert_eq(#lines, 2, "vendor plus loading")
    assert_eq(lines[1].text, "Vendor: 10c", "the vendor line first")
    assert_eq(lines[2].text, "Prices loading", "the loading line second")

    -- Every market line switched off: the loading line has nothing to
    -- stand in for, so it goes too.
    db = Market.EnsureDB(nil)
    db.settings.buyout = false
    db.settings.market = false
    lines = Tooltip.MarketLines(db, 2589, info, now, nil, nil, nil,
        { loading = true })
    assert_eq(#lines, 0, "no market lines on, no loading line either")

    -- A recent price on file is a real answer: it stands in place of
    -- the loading line while the next snapshot is on its way.
    db = Market.EnsureDB(nil)
    db.prices[2589] = { unit = 80, seen = now - 60, auctions = 1, quantity = 1,
        history = { { day = 100, unit = 80 } } }
    lines = Tooltip.MarketLines(db, 2589, info, now, nil, nil, nil,
        { loading = true })
    for _, line in ipairs(lines) do
        assert_eq(string.find(line.text, "Prices loading", 1, true), nil,
            "a recent price is no loading state")
    end
end

function tests.ItemTooltipHandlerHonorsBindState(ns, assert_eq)
    -- The handler reads client globals directly: save them, stub them
    -- for one tooltip build, and put everything back so the other
    -- tests see a clean world.
    local names = { "GameTooltip", "C_Item", "time", "UnitGUID",
        "ITEM_SOULBOUND", "ITEM_BIND_ON_EQUIP", "BreakUpLargeNumbers" }
    local saved = {}
    for _, name in ipairs(names) do
        saved[name] = _G[name]
    end

    local ok, err = pcall(function()
        -- A tooltip that records every line it is handed.
        local calls = {}
        local function note(kind, ...)
            calls[#calls + 1] = { kind = kind, args = { ... } }
        end
        _G.GameTooltip = {
            AddLine = function(_, ...) note("AddLine", ...) end,
            AddDoubleLine = function(_, ...) note("AddDoubleLine", ...) end,
            GetOwner = function() return nil end,
        }
        _G.C_Item = {
            GetItemInfo = function()
                return nil, nil, 2, 25, nil, nil, nil, nil,
                    "INVTYPE_CHEST", nil, 50
            end,
        }
        _G.time = function() return 100000 end
        _G.UnitGUID = function() return "guid-me" end
        _G.ITEM_SOULBOUND = "Soulbound"
        _G.ITEM_BIND_ON_EQUIP = "Binds when equipped"
        _G.BreakUpLargeNumbers = function(n) return "N" .. n end

        local function texts()
            local found = {}
            for _, call in ipairs(calls) do
                for _, arg in ipairs(call.args) do
                    if type(arg) == "string" then
                        found[#found + 1] = arg
                    end
                end
            end
            return found
        end
        local function has(list, needle)
            for _, text in ipairs(list) do
                if string.find(text, needle, 1, true) then return true end
            end
            return false
        end

        marketNs.db = pricedDB(100000)
        marketNs.db.prices[2589].quantity = 1500

        -- A soulbound chest: the market block shows with its coins on
        -- the right, but the auction advice is closed off.
        Tooltip.OnItemTooltip(_G.GameTooltip, { id = 2589,
            lines = { { leftText = "Soulbound" } } })
        local buyout
        for _, call in ipairs(calls) do
            if call.kind == "AddDoubleLine" and type(call.args[1]) == "string"
                and string.find(call.args[1], "^Lowest buyout") then
                buyout = call
            end
        end
        assert_eq(buyout ~= nil, true, "a Lowest buyout double line was added")
        assert_eq(type(buyout.args[2]) == "string" and buyout.args[2] ~= "", true,
            "the buyout line carries non-empty coins on the right")
        assert_eq(string.find(buyout.args[1], "listed", 1, true), nil,
            "the buyout label does not count listings")
        assert_eq(has(texts(), "auction it"), false,
            "a soulbound item is never advised to auction")

        -- The same chest before it is equipped: unbound, so the advice
        -- comes back as an AddLine.
        calls = {}
        Tooltip.OnItemTooltip(_G.GameTooltip, { id = 2589,
            lines = { { leftText = "Binds when equipped" } } })
        local advised = false
        for _, call in ipairs(calls) do
            if call.kind == "AddLine" and type(call.args[1]) == "string"
                and string.find(call.args[1], "Mehlo: auction it", 1, true) then
                advised = true
            end
        end
        assert_eq(advised, true, "an unbound item is advised to auction via AddLine")

        -- No readable lines: the bind state is unknown, so nothing is
        -- advised even with no owner on the tooltip.
        calls = {}
        Tooltip.OnItemTooltip(_G.GameTooltip, { id = 2589 })
        assert_eq(has(texts(), "auction it"), false,
            "no lines, no auction advice")
    end)

    for _, name in ipairs(names) do
        _G[name] = saved[name]
    end
    marketNs.db = nil
    assert(ok, err)
end

function tests.SettingsLabelsFitAndCarryTooltips(ns, assert_eq)
    for _, box in ipairs(Settings.CHECKBOXES) do
        assert_eq(#box.label <= 28, true, box.key .. " label fits one line")
        assert_eq(type(box.tooltip), "string", box.key .. " tooltip is a string")
        assert_eq(#box.tooltip > 0, true, box.key .. " tooltip is not empty")
    end
end

function tests.SettingsPanelPassesTheCheckboxTooltip(ns, assert_eq)
    local saved = _G.Settings
    local savedDB = marketNs.db
    local tooltips = {}
    _G.Settings = {
        RegisterVerticalLayoutCategory = function(name) return { name = name } end,
        RegisterAddOnSetting = function() return {} end,
        CreateCheckbox = function(_, _, tooltip)
            tooltips[#tooltips + 1] = tooltip
        end,
        RegisterAddOnCategory = function() end,
    }
    marketNs.db = Market.EnsureDB(nil)
    local ok, err = pcall(Settings.RegisterCategory)
    _G.Settings = saved
    marketNs.db = savedDB
    assert(ok, err)
    assert_eq(#tooltips, #Settings.CHECKBOXES, "one checkbox per box")
    for i, box in ipairs(Settings.CHECKBOXES) do
        assert_eq(tooltips[i] ~= nil, true, box.key .. " gets a tooltip")
        assert_eq(tooltips[i], box.tooltip, box.key .. " tooltip is the third argument")
    end
end

function tests.ItemTooltipHandlerAsksTheBagSlot(ns, assert_eq)
    -- The handler reads the bag slot's own bind answer through
    -- ItemLocation and C_Item: save the globals, stub them for one
    -- tooltip build, and put everything back so the other tests see a
    -- clean world.
    local names = { "GameTooltip", "C_Item", "ItemLocation", "time",
        "UnitGUID", "ITEM_SOULBOUND", "ITEM_BIND_ON_EQUIP",
        "BreakUpLargeNumbers" }
    local saved = {}
    for _, name in ipairs(names) do
        saved[name] = _G[name]
    end

    local ok, err = pcall(function()
        -- What the stubbed IsBound answers; flipped per scenario below.
        local boundAnswer

        -- A tooltip whose owner is a bag slot button: bag 0, slot 1.
        local calls = {}
        local function note(kind, ...)
            calls[#calls + 1] = { kind = kind, args = { ... } }
        end
        _G.GameTooltip = {
            AddLine = function(_, ...) note("AddLine", ...) end,
            AddDoubleLine = function(_, ...) note("AddDoubleLine", ...) end,
            GetOwner = function()
                return {
                    GetBagID = function() return 0 end,
                    GetID = function() return 1 end,
                }
            end,
        }
        _G.C_Item = {
            GetItemInfo = function()
                return nil, nil, 2, 25, nil, nil, nil, nil,
                    "INVTYPE_CHEST", nil, 50
            end,
            IsBound = function(location) return boundAnswer end,
        }
        _G.ItemLocation = {
            CreateFromBagAndSlot = function(_, bag, slot)
                return { bag = bag, slot = slot }
            end,
        }
        _G.time = function() return 100000 end
        _G.UnitGUID = function() return "guid-me" end
        _G.ITEM_SOULBOUND = "Soulbound"
        _G.ITEM_BIND_ON_EQUIP = "Binds when equipped"
        _G.BreakUpLargeNumbers = function(n) return "N" .. n end

        local function texts()
            local found = {}
            for _, call in ipairs(calls) do
                for _, arg in ipairs(call.args) do
                    if type(arg) == "string" then
                        found[#found + 1] = arg
                    end
                end
            end
            return found
        end
        local function has(list, needle)
            for _, text in ipairs(list) do
                if string.find(text, needle, 1, true) then return true end
            end
            return false
        end

        marketNs.db = pricedDB(100000)

        -- A tooltip with no lines at all: the bind answer comes only
        -- from the bag slot.
        -- Bound in the bag: no auction advice.
        boundAnswer = true
        Tooltip.OnItemTooltip(_G.GameTooltip, { id = 2589 })
        assert_eq(has(texts(), "auction it"), false,
            "a bound bag slot is never advised to auction")

        -- Unbound in the bag: the auction advice comes back as an
        -- AddLine.
        calls = {}
        boundAnswer = false
        Tooltip.OnItemTooltip(_G.GameTooltip, { id = 2589 })
        local advised = false
        for _, call in ipairs(calls) do
            if call.kind == "AddLine" and type(call.args[1]) == "string"
                and string.find(call.args[1], "Mehlo: auction it", 1, true) then
                advised = true
            end
        end
        assert_eq(advised, true, "an unbound bag slot is advised to auction via AddLine")

        -- IsBound raising: the handler must swallow it and still add no
        -- auction advice. A call that escaped would fail the test.
        calls = {}
        _G.C_Item.IsBound = function() error("x") end
        Tooltip.OnItemTooltip(_G.GameTooltip, { id = 2589 })
        assert_eq(has(texts(), "auction it"), false,
            "a failed bind answer adds no auction advice")
    end)

    for _, name in ipairs(names) do
        _G[name] = saved[name]
    end
    marketNs.db = nil
    assert(ok, err)
end

function tests.ZeroDisenchantEstimateAddsNoLine(ns, assert_eq)
    local now = 100000
    local info = { vendor = 50, quality = 2, itemLevel = 25, equipLoc = "INVTYPE_CHEST" }

    -- Every disenchant material priced at zero, so the estimate is 0.
    local db = pricedDB(now)
    db.prices[11083].unit = 0
    db.prices[10998].unit = 0
    db.prices[11084].unit = 0
    local lines = Tooltip.MarketLines(db, 2589, info, now, "guid-enchanter")
    for _, line in ipairs(lines) do
        assert_eq(string.find(line.text, "Disenchant", 1, true), nil,
            "a zero estimate adds no disenchant line")
    end
    assert_eq(lines[#lines].text == "Mehlo: disenchant it", false,
        "a zero estimate earns no disenchant advice")

    -- A zero vendor price is no price at all, so no vendor line either.
    info.vendor = 0
    lines = Tooltip.MarketLines(db, 2589, info, now, "guid-enchanter")
    for _, line in ipairs(lines) do
        assert_eq(string.find(line.text, "Vendor:", 1, true), nil,
            "a zero vendor price adds no vendor line")
    end
end

function tests.ItemTooltipHandlerRendersMoneyWithGetMoneyString(ns, assert_eq)
    -- The coins on the right of a money line come from the game's own
    -- money renderer when one is reachable, and from the plain Market
    -- fallback when it is not: save the globals, stub them for one
    -- tooltip build, and put everything back so the other tests see a
    -- clean world.
    local names = { "GameTooltip", "C_Item", "time", "UnitGUID",
        "GetMoneyString", "GetCoinTextureString", "BreakUpLargeNumbers",
        "ITEM_BIND_ON_EQUIP" }
    local saved = {}
    for _, name in ipairs(names) do
        saved[name] = _G[name]
    end

    local ok, err = pcall(function()
        -- A tooltip with no owner, so the stack count stays at 1.
        local calls = {}
        local function note(kind, ...)
            calls[#calls + 1] = { kind = kind, args = { ... } }
        end
        _G.GameTooltip = {
            AddLine = function(_, ...) note("AddLine", ...) end,
            AddDoubleLine = function(_, ...) note("AddDoubleLine", ...) end,
            GetOwner = function() return nil end,
        }
        _G.C_Item = {
            GetItemInfo = function()
                return nil, nil, 2, 25, nil, nil, nil, nil,
                    "INVTYPE_CHEST", nil, 50
            end,
        }
        _G.time = function() return 100000 end
        _G.UnitGUID = function() return "guid-me" end
        _G.GetMoneyString = function(copper, separate)
            return "$" .. copper .. (separate and "!" or "")
        end
        _G.GetCoinTextureString = nil
        _G.BreakUpLargeNumbers = function(n) return "N" .. n end
        _G.ITEM_BIND_ON_EQUIP = "Binds when equipped"

        marketNs.db = pricedDB(100000)

        -- First build: the stubbed money renderer answers, so the
        -- buyout coins on the right carry its exact shape.
        Tooltip.OnItemTooltip(_G.GameTooltip, { id = 2589,
            lines = { { leftText = "Binds when equipped" } } })
        local buyout
        for _, call in ipairs(calls) do
            if call.kind == "AddDoubleLine" and type(call.args[1]) == "string"
                and string.find(call.args[1], "^Lowest buyout") then
                buyout = call
            end
        end
        assert_eq(buyout ~= nil, true, "a Lowest buyout double line was added")
        assert_eq(buyout.args[2], "$200!",
            "the buyout coins render through GetMoneyString")

        -- Second build with the money renderer gone: the plain Market
        -- fallback takes over on the right.
        calls = {}
        _G.GetMoneyString = nil
        Tooltip.OnItemTooltip(_G.GameTooltip, { id = 2589,
            lines = { { leftText = "Binds when equipped" } } })
        local fallback
        for _, call in ipairs(calls) do
            if call.kind == "AddDoubleLine" and type(call.args[1]) == "string"
                and string.find(call.args[1], "^Lowest buyout") then
                fallback = call
            end
        end
        assert_eq(fallback ~= nil, true,
            "a Lowest buyout double line was added again")
        assert_eq(fallback.args[2], "2s",
            "without GetMoneyString the plain Market fallback renders the coins")
    end)

    for _, name in ipairs(names) do
        _G[name] = saved[name]
    end
    marketNs.db = nil
    assert(ok, err)
end

function tests.MarketValueLabelSaysDaysOfDataOnlyWhenThin(ns, assert_eq)
    local now = 100 * DAY
    local db = Market.EnsureDB(nil)
    db.settings.market = true
    db.settings.advice = false
    db.prices[2589] = { unit = 80, seen = now - 60, auctions = 1, quantity = 1, history = {
        { day = 99, unit = 90 }, { day = 100, unit = 80 } } }

    local function marketLine(lines)
        for _, line in ipairs(lines) do
            if string.find(line.text, "Market value", 1, true) then
                return line
            end
        end
        return nil
    end
    local function noJunk(lines, message)
        for _, line in ipairs(lines) do
            assert_eq(string.find(line.text, "confidence", 1, true), nil, message)
            assert_eq(string.find(line.text, "listed", 1, true), nil, message)
        end
    end

    -- Two days of data: thin, so the label and the text both say how
    -- many days the value rests on.
    local lines = Tooltip.MarketLines(db, 2589, {}, now)
    assert_eq(marketLine(lines) ~= nil, true, "a market line shows")
    assert_eq(marketLine(lines).left, "Market value (2 days of data):",
        "a thin market value label says its days of data")
    assert_eq(string.find(marketLine(lines).text, "(2 days of data)", 1, true) ~= nil, true,
        "the thin market value text says its days of data")
    noJunk(lines, "the thin label mentions neither confidence nor listings")

    -- Three days of data: confident, so no suffix anywhere.
    db.prices[2589].history = {
        { day = 98, unit = 100 }, { day = 99, unit = 120 }, { day = 100, unit = 80 } }
    lines = Tooltip.MarketLines(db, 2589, {}, now)
    assert_eq(marketLine(lines).left, "Market value:",
        "a confident market value label stands alone")
    assert_eq(string.find(marketLine(lines).text, "(", 1, true), nil,
        "a confident market value text carries no suffix")
    noJunk(lines, "the confident label mentions neither confidence nor listings")
end

function tests.TooltipHasAtMostOneMehloPrefix(ns, assert_eq)
    local now = 100 * DAY
    local info = { vendor = 50, quality = 2, itemLevel = 25, equipLoc = "INVTYPE_CHEST" }

    local function mehloLines(lines)
        local found = {}
        for _, line in ipairs(lines) do
            if string.sub(line.text, 1, 6) == "Mehlo:" then
                found[#found + 1] = line
            end
        end
        return found
    end

    -- Vendor, a recent auction price, a confident market value and the
    -- disenchant estimate: exactly one advice line, and it closes the
    -- block.
    local db = Market.EnsureDB(nil)
    db.settings.vendor = true
    db.settings.market = true
    db.prices[2589] = { unit = 100, seen = now - 7200, auctions = 3, history = {
        { day = 98, unit = 100 }, { day = 99, unit = 120 }, { day = 100, unit = 80 } } }
    db.prices[11083] = { unit = 40, seen = now - 60, auctions = 2 }
    db.prices[10998] = { unit = 150, seen = now - 60, auctions = 1 }
    db.prices[11084] = { unit = 900, seen = now - 60, auctions = 1 }
    db.enchanters = { ["guid-enchanter"] = 225 }
    local lines = Tooltip.MarketLines(db, 2589, info, now, "guid-enchanter")
    local mehlo = mehloLines(lines)
    assert_eq(#mehlo, 1, "exactly one line carries the Mehlo prefix")
    assert_eq(lines[#lines].text, "Mehlo: disenchant it", "the advice line is the last")

    -- While a snapshot loads over a db with no price on file, the
    -- loading line stands in for every market line and no advice shows.
    local empty = Market.EnsureDB(nil)
    empty.settings.vendor = true
    empty.settings.market = true
    lines = Tooltip.MarketLines(empty, 2589, info, now, "guid-enchanter", nil, nil,
        { loading = true })
    mehlo = mehloLines(lines)
    assert_eq(#mehlo, 0, "a loading block carries no Mehlo line")
    assert_eq(lines[#lines].text, "Prices loading", "the loading line closes the block")
end

function tests.StatusTextNamesTheStateOfPrices(ns, assert_eq)
    assert_eq(Market.StatusText(Market.EnsureDB(nil), 1000),
        "Click Scan prices at the auction house to load prices",
        "no snapshot yet points at the auction house")

    -- A request inside the cooldown with nothing delivered: the
    -- snapshot is still on its way.
    assert_eq(Market.StatusText(
        { replicateRequested = 900, replicateDelivered = nil }, 1000),
        "Prices loading", "a waiting snapshot is loading")

    -- Otherwise the age of the newest delivered snapshot, in the age
    -- buckets.
    local now = 100000
    assert_eq(Market.StatusText(
        { replicateRequested = now - 8 * 3600 - 5, replicateDelivered = now - 8 * 3600 }, now),
        "Prices from 8h ago", "an hours old delivery")
    assert_eq(Market.StatusText(
        { replicateDelivered = now - 30 }, now),
        "Prices from just now", "a seconds old delivery")
    assert_eq(Market.StatusText(
        { replicateDelivered = now - 5 * 60 }, now),
        "Prices from 5m ago", "a minutes old delivery")
    assert_eq(Market.StatusText(
        { replicateDelivered = now - 3 * DAY }, now),
        "Prices from 3d ago", "a days old delivery")

    -- A request newer than the older delivery: a new wait has begun.
    assert_eq(Market.StatusText(
        { replicateRequested = now - 10, replicateDelivered = now - 3600 }, now),
        "Prices loading", "a newer request is loading again")

    -- Junk answers all fall back to the auction house hint.
    assert_eq(Market.StatusText(nil, 1000),
        "Click Scan prices at the auction house to load prices", "no db at all")
    assert_eq(Market.StatusText("x", 1000),
        "Click Scan prices at the auction house to load prices", "db not a table")
    assert_eq(Market.StatusText({ replicateDelivered = "junk" }, 1000),
        "Click Scan prices at the auction house to load prices", "a junk delivery is no delivery")
    assert_eq(Market.StatusText({ replicateDelivered = 1000 }, nil),
        "Click Scan prices at the auction house to load prices", "no time known")
end

function tests.CompartmentLinesNameTheAddonThenTheStatus(ns, assert_eq)
    -- Pure: the lines the compartment hover shows can be read straight
    -- off without any client globals.
    local lines = Settings.CompartmentLines(Market.EnsureDB(nil), 1000)
    assert_eq(#lines, 2, "the addon's name plus one status line")
    assert_eq(lines[1].text, "Mehlo Market", "the addon's name leads")
    assert_eq(lines[2].text, "Click Scan prices at the auction house to load prices",
        "no snapshot yet points at the auction house")
    assert_eq(lines[2].r, 0.6, "the status reads grey")

    -- With a delivery on file the status says how old the prices are.
    lines = Settings.CompartmentLines(
        { replicateDelivered = 100000 - 8 * 3600 }, 100000)
    assert_eq(lines[2].text, "Prices from 8h ago", "an hours old delivery says its age")
end

function tests.CompartmentEnterShowsTheTooltipAndLeaveHidesIt(ns, assert_eq)
    -- The handlers read the client globals directly: save them, stub
    -- them for one hover, and put everything back so the other tests
    -- see a clean world.
    local names = { "GameTooltip", "time", "MehloSkillsDB", "GetBuildInfo" }
    local saved = {}
    for _, name in ipairs(names) do
        saved[name] = _G[name]
    end

    local ok, err = pcall(function()
        -- A tooltip that records every call it is handed.
        local calls = {}
        local function note(kind, ...)
            calls[#calls + 1] = { kind = kind, args = { ... } }
        end
        _G.GameTooltip = {
            SetOwner = function(_, ...) note("SetOwner", ...) end,
            SetText = function(_, ...) note("SetText", ...) end,
            AddLine = function(_, ...) note("AddLine", ...) end,
            Show = function() note("Show") end,
            Hide = function() note("Hide") end,
        }
        _G.time = function() return 100000 end
        _G.MehloSkillsDB = nil
        _G.GetBuildInfo = nil
        marketNs.db = Market.EnsureDB({ replicateDelivered = 100000 - 3600 })

        _G.MehloMarket_OnCompartmentEnter("MehloMarket", "button")
        assert_eq(#calls, 5, "owner, title, status, note, show")
        assert_eq(calls[1].kind, "SetOwner", "the tooltip is owned first")
        assert_eq(calls[1].args[1], "button", "anchored to the compartment button")
        assert_eq(calls[1].args[2], "ANCHOR_LEFT", "to the left of it")
        assert_eq(calls[2].kind, "SetText", "the title is the text")
        assert_eq(calls[2].args[1], "Mehlo Market", "the addon's name")
        assert_eq(calls[3].kind, "AddLine", "the status is one added line")
        assert_eq(calls[3].args[1], "Prices from 1h ago", "an hours old delivery says its age")
        assert_eq(calls[3].args[2], 0.6, "the status reads grey")
        assert_eq(calls[4].kind, "AddLine", "the note is another added line")
        assert_eq(calls[4].args[1], "Needs Mehlo Skills to know what your other characters can craft", "the note text")
        assert_eq(calls[4].args[2], 0.6, "the note reads grey")
        assert_eq(calls[5].kind, "Show", "then the tooltip shows")

        calls = {}
        _G.MehloMarket_OnCompartmentLeave()
        assert_eq(#calls, 1, "leaving hides the tooltip only")
        assert_eq(calls[1].kind, "Hide", "hidden")

        -- No tooltip at all: both handlers return without touching one.
        _G.GameTooltip = nil
        _G.MehloMarket_OnCompartmentEnter("MehloMarket", "button")
        _G.MehloMarket_OnCompartmentLeave()
    end)

    for _, name in ipairs(names) do
        _G[name] = saved[name]
    end
    marketNs.db = nil
    assert(ok, err)
end

function tests.CompartmentClickOpensTheSettingsPageOnlyOutOfCombat(ns, assert_eq)
    -- The click reads the client globals directly: save them, stub them
    -- for one click, and put everything back so the other tests see a
    -- clean world. The category lives on the addon's own Settings
    -- table, not on the global one.
    local names = { "Settings", "InCombatLockdown" }
    local saved = {}
    for _, name in ipairs(names) do
        saved[name] = _G[name]
    end
    local savedCategory = Settings.category

    local ok, err = pcall(function()
        local opened = {}
        _G.Settings = {
            OpenToCategory = function(id) opened[#opened + 1] = id end,
        }
        _G.InCombatLockdown = function() return false end
        Settings.category = { GetID = function() return 42 end }

        _G.MehloMarket_OnCompartmentClick()
        assert_eq(#opened, 1, "one open per click")
        assert_eq(opened[1], 42, "the settings category's own id")

        -- In combat nothing is touched at all.
        _G.InCombatLockdown = function() return true end
        _G.MehloMarket_OnCompartmentClick()
        assert_eq(#opened, 1, "combat closes the click off")

        -- Without a registered category there is nothing to open, and
        -- the click must not raise either.
        _G.InCombatLockdown = function() return false end
        Settings.category = nil
        _G.MehloMarket_OnCompartmentClick()
        assert_eq(#opened, 1, "no category, no open")

        -- A Blizzard-side failure must never break the click.
        Settings.category = { GetID = function() return 42 end }
        _G.Settings.OpenToCategory = function() error("boom") end
        _G.MehloMarket_OnCompartmentClick()
        assert_eq(#opened, 1, "an erroring open is swallowed")
    end)

    for _, name in ipairs(names) do
        _G[name] = saved[name]
    end
    Settings.category = savedCategory
    assert(ok, err)
end

-- Keep tests: the verdict from Keep.Verdict can replace or remove the
-- advice line. Every test keeps the function unique so the test runner
-- can find it by name.

local function keepPricedDB(now)
    -- Minimal db with vendor price showing, so the advice line normally
    -- appears.
    local db = {
        version = 1,
        prices = {
            [2589] = { unit = 200, seen = now - 7200, auctions = 3 },
        },
        enchanters = {},
        settings = { vendor = true },
    }
    return db
end

local function noPricesDB()
    return {
        version = 1,
        prices = {},
        enchanters = {},
        settings = { vendor = true },
    }
end

function tests.LinesHasKeepAndDefaultsToTrue(ns, assert_eq)
    -- The LINES list includes keep and LINE_DEFAULTS has keep = true.
    local has = false
    for _, key in ipairs(Market.LINES) do
        if key == "keep" then has = true end
    end
    assert_eq(has, true, "keep is in Market.LINES")
    assert_eq(Market.LINE_DEFAULTS.keep, true, "keep defaults to true")
end

function tests.KeepSanitizerDefaultsTrueAndPreservesSavedFalse(ns, assert_eq)
    -- A save without keep gets true from the default.
    local db = Market.EnsureDB({})
    assert_eq(db.settings.keep, true, "missing keep defaults to true")
    -- A save with keep = false stays false.
    db = Market.EnsureDB({ settings = { keep = false } })
    assert_eq(db.settings.keep, false, "saved false stays false")
    -- A save with keep = true stays true.
    db = Market.EnsureDB({ settings = { keep = true } })
    assert_eq(db.settings.keep, true, "saved true stays true")
    -- A junk value falls back to true.
    db = Market.EnsureDB({ settings = { keep = "yes" } })
    assert_eq(db.settings.keep, true, "a junk value falls back to true")
end

function tests.KeepSendReplacesTheAdviceLine(ns, assert_eq)
    local now = 100000
    local db = keepPricedDB(now)
    local info = { vendor = 50 }
    local verdict = { kind = "send", to = "AltChar", make = "Bolt of Linen Cloth" }
    local lines = Tooltip.MarketLines(db, 2589, info, now, nil, nil, nil,
        { keep = verdict })
    -- Last line should be the send verdict line.
    local last = lines[#lines]
    assert_eq(last.text, "Mehlo: send it to AltChar to make Bolt of Linen Cloth",
        "send verdict replaces the advice line")
    assert_eq(last.r, 1, "send verdict uses ADVICE red")
    assert_eq(last.g, 0.82, "send verdict uses ADVICE green")
    assert_eq(last.b, 0, "send verdict uses ADVICE blue")
end

function tests.KeepKeepWordingExact(ns, assert_eq)
    local now = 100000
    local db = keepPricedDB(now)
    local info = { vendor = 50 }
    local verdict = { kind = "keep", make = "Bolt of Linen Cloth" }
    local lines = Tooltip.MarketLines(db, 2589, info, now, nil, nil, nil,
        { keep = verdict })
    local last = lines[#lines]
    assert_eq(last.text, "Mehlo: use it to make Bolt of Linen Cloth",
        "a keep verdict for the holder reads as use")
    assert_eq(last.r, 1, "keep verdict uses ADVICE red")
    assert_eq(last.g, 0.82, "keep verdict uses ADVICE green")
    assert_eq(last.b, 0, "keep verdict uses ADVICE blue")
end

function tests.KeepMaybeRemovesAdviceAndAddsGreyLine(ns, assert_eq)
    local now = 100 * DAY
    local db = keepPricedDB(now)
    db.settings.market = true
    db.prices[2589] = { unit = 200, seen = now - 7200, auctions = 3, history = {
        { day = 98, unit = 200 }, { day = 99, unit = 220 }, { day = 100, unit = 200 } } }
    local info = { vendor = 50 }
    local verdict = { kind = "maybe", name = "TailorChar", prof = "Tailoring" }
    local lines = Tooltip.MarketLines(db, 2589, info, now, nil, nil, nil,
        { keep = verdict })
    -- Price lines should still show.
    local foundVendor = false
    local foundBuyout = false
    local foundMarket = false
    local foundAdvice = false
    local foundMaybe = false
    for _, l in ipairs(lines) do
        if string.find(l.text, "Vendor:", 1, true) then foundVendor = true end
        if string.find(l.text, "Lowest buyout", 1, true) then foundBuyout = true end
        if string.find(l.text, "Market value", 1, true) then foundMarket = true end
        if string.find(l.text, "Mehlo:", 1, true) then
            if string.find(l.text, "may need this", 1, true) then
                foundMaybe = true
            else
                foundAdvice = true
            end
        end
    end
    assert_eq(foundVendor, true, "vendor price line stays with maybe")
    assert_eq(foundBuyout, true, "buyout price line stays with maybe")
    assert_eq(foundMarket, true, "market value line stays with maybe")
    assert_eq(foundAdvice, false, "no ordinary advice line with maybe")
    assert_eq(foundMaybe, true, "the maybe grey line replaces the advice")
    -- The maybe line is grey.
    local last = lines[#lines]
    assert_eq(last.text, "Mehlo: TailorChar may need this for Tailoring. Open their profession window to check.",
        "maybe line has the exact wording")
    assert_eq(last.r, 0.6, "maybe line uses DOUBTFUL red")
    assert_eq(last.g, 0.6, "maybe line uses DOUBTFUL green")
    assert_eq(last.b, 0.6, "maybe line uses DOUBTFUL blue")
end

function tests.KeepSendNoPricesReturnsOneLine(ns, assert_eq)
    local now = 100000
    local db = noPricesDB()
    local info = {}
    -- No vendor, no listing, no market value, no disenchant at all.
    local verdict = { kind = "send", to = "AltChar", make = "Bolt of Linen Cloth" }
    local lines = Tooltip.MarketLines(db, 2589, info, now, nil, nil, nil,
        { keep = verdict })
    assert_eq(#lines, 1, "send with no prices returns exactly one line")
    assert_eq(lines[1].text, "Mehlo: send it to AltChar to make Bolt of Linen Cloth",
        "the verdict line shows without any price lines")
end

function tests.KeepMaybeNoPricesReturnsGreyLine(ns, assert_eq)
    local now = 100000
    local db = noPricesDB()
    local info = {}
    local verdict = { kind = "maybe", name = "TailorChar", prof = "Tailoring" }
    local lines = Tooltip.MarketLines(db, 2589, info, now, nil, nil, nil,
        { keep = verdict })
    assert_eq(#lines, 1, "maybe with no prices returns exactly one line")
    assert_eq(lines[1].text, "Mehlo: TailorChar may need this for Tailoring. Open their profession window to check.",
        "the maybe line shows without any price lines")
    assert_eq(lines[1].r, 0.6, "maybe line uses grey")
    assert_eq(lines[1].g, 0.6, "maybe line uses grey")
    assert_eq(lines[1].b, 0.6, "maybe line uses grey")
end

function tests.KeepSettingOffReturnsSameLines(ns, assert_eq)
    -- When shows.keep == false, the verdict is ignored and the output is
    -- the same as a call without opts.keep.
    local now = 100000
    local db = keepPricedDB(now)
    db.settings.keep = false
    local info = { vendor = 50 }
    local verdict = { kind = "send", to = "AltChar", make = "Bolt of Linen Cloth" }
    local withKeepOff = Tooltip.MarketLines(db, 2589, info, now, nil, nil, nil,
        { keep = verdict })
    local withoutKeep = Tooltip.MarketLines(db, 2589, info, now, nil, nil, nil, {})
    assert_eq(#withKeepOff, #withoutKeep, "keep off returns the same line count as without keep")
    for i = 1, #withKeepOff do
        assert_eq(withKeepOff[i].text, withoutKeep[i].text,
            "line " .. i .. " text matches when keep is off")
    end
end

function tests.KeepAdviceSettingOffHidesVerdictLine(ns, assert_eq)
    -- When shows.advice == false, the verdict is ignored. No verdict
    -- line and no advice line show, but the vendor price line and the
    -- lowest buyout line stay.
    local function hasLineWith(lines, needle)
        for _, l in ipairs(lines) do
            if string.find(l.text, needle, 1, true) then return true end
        end
        return false
    end
    local now = 100000
    local db = keepPricedDB(now)
    db.settings.advice = false
    local info = { vendor = 50 }
    local verdict = { kind = "send", to = "AltChar", make = "Bolt of Linen Cloth" }
    local withAdviceOff = Tooltip.MarketLines(db, 2589, info, now, nil, nil, nil,
        { keep = verdict })
    -- The vendor price line still shows; no verdict line and no advice line.
    assert_eq(hasLineWith(withAdviceOff, "Vendor: 50c"), true,
        "advice off: vendor line is present")
    local function hasMehlo(lines)
        for _, l in ipairs(lines) do
            if string.find(l.text, "Mehlo:", 1, true) then return true end
        end
        return false
    end
    assert_eq(hasMehlo(withAdviceOff), false, "no verdict line and no advice line when advice is off")
    -- Same as if keep were not passed.
    local plain = Tooltip.MarketLines(db, 2589, info, now, nil, nil, nil, {})
    assert_eq(#withAdviceOff, #plain, "advice off matches the same call without keep")
end

function tests.KeepMalformedVerdictIgnored(ns, assert_eq)
    -- A malformed verdict (kind unknown, missing make, empty make) is
    -- ignored, and today's advice shows. The fixture has vendor 50c and
    -- auction 2s, so Market.Advise picks auction.
    local now = 100000
    local db = keepPricedDB(now)
    local info = { vendor = 50 }
    local todayAdvice = "Mehlo: auction it"

    -- Unknown kind.
    local lines1 = Tooltip.MarketLines(db, 2589, info, now, nil, nil, nil,
        { keep = { kind = "unknown", to = "X", make = "Y" } })
    local last1 = lines1[#lines1]
    assert_eq(last1.text, todayAdvice, "unknown kind is ignored, today's advice shows")

    -- Missing make field.
    local lines2 = Tooltip.MarketLines(db, 2589, info, now, nil, nil, nil,
        { keep = { kind = "keep" } })
    local last2 = lines2[#lines2]
    assert_eq(last2.text, todayAdvice, "missing make in keep is ignored")

    -- Empty make string.
    local lines3 = Tooltip.MarketLines(db, 2589, info, now, nil, nil, nil,
        { keep = { kind = "keep", make = "" } })
    local last3 = lines3[#lines3]
    assert_eq(last3.text, todayAdvice, "empty make in keep is ignored")

    -- Nil to for send kind.
    local lines4 = Tooltip.MarketLines(db, 2589, info, now, nil, nil, nil,
        { keep = { kind = "send", make = "Bolt" } })
    local last4 = lines4[#lines4]
    assert_eq(last4.text, todayAdvice, "missing to in send is ignored")

    -- Empty to for send kind.
    local lines5 = Tooltip.MarketLines(db, 2589, info, now, nil, nil, nil,
        { keep = { kind = "send", to = "", make = "Bolt" } })
    local last5 = lines5[#lines5]
    assert_eq(last5.text, todayAdvice, "empty to in send is ignored")

    -- Nil make for send kind.
    local lines6 = Tooltip.MarketLines(db, 2589, info, now, nil, nil, nil,
        { keep = { kind = "send", to = "X" } })
    local last6 = lines6[#lines6]
    assert_eq(last6.text, todayAdvice, "missing make in send is ignored")

    -- Nil name for maybe kind.
    local lines7 = Tooltip.MarketLines(db, 2589, info, now, nil, nil, nil,
        { keep = { kind = "maybe", prof = "Tailoring" } })
    local last7 = lines7[#lines7]
    assert_eq(last7.text, todayAdvice, "missing name in maybe is ignored")

    -- Empty name for maybe kind.
    local lines8 = Tooltip.MarketLines(db, 2589, info, now, nil, nil, nil,
        { keep = { kind = "maybe", name = "", prof = "Tailoring" } })
    local last8 = lines8[#lines8]
    assert_eq(last8.text, todayAdvice, "empty name in maybe is ignored")

    -- Nil prof for maybe kind.
    local lines9 = Tooltip.MarketLines(db, 2589, info, now, nil, nil, nil,
        { keep = { kind = "maybe", name = "X" } })
    local last9 = lines9[#lines9]
    assert_eq(last9.text, todayAdvice, "missing prof in maybe is ignored")

    -- Empty prof for maybe kind.
    local lines10 = Tooltip.MarketLines(db, 2589, info, now, nil, nil, nil,
        { keep = { kind = "maybe", name = "X", prof = "" } })
    local last10 = lines10[#lines10]
    assert_eq(last10.text, todayAdvice, "empty prof in maybe is ignored")
end

-- KeepVerdict tests: the gate that calls Keep.Verdict through pcall.

-- A skills DB with two same-realm same-faction characters. The logged-in
-- character (playerGUID prefix) is a leatherworker. The other character
-- is a tailor who knows Bolt of Linen Cloth (out=2996, reagent 2589 x2,
-- skill 10).
local function keepVerdictSkillsDB()
    return {
        version = 1,
        characters = {
            ["Player-6925-AAAA0001"] = {
                name = "Logger",
                faction = "Alliance",
                professions = {
                    Leatherworking = {
                        skill = 50,
                        max = 300,
                        recipes = {},
                    },
                },
            },
            ["Player-6925-AAAA0002"] = {
                name = "Tailor",
                faction = "Alliance",
                professions = {
                    Tailoring = {
                        skill = 10,
                        max = 300,
                        recipes = {
                            { out = 2996, learned = true, r = { { id = 2589, qty = 2 } }, diff = 0 },
                        },
                    },
                },
            },
        },
    }
end

-- The paths entry that matches the tailor's recipe: Tailoring,
-- out=2996, from=1, to=43, reagent 2589 x2.
local function keepVerdictPaths()
    return {
        entries = {
            { prof = "Tailoring", out = 2996, from = 1, to = 43,
                r = { { id = 2589, n = 2 } } },
        },
    }
end

-- Save and restore ns.Paths around a test that replaces it.
local function withPaths(fn)
    local saved = marketNs.Paths
    marketNs.Paths = keepVerdictPaths()
    local ok, err = pcall(fn)
    marketNs.Paths = saved
    assert(ok, err)
end

function tests.KeepVerdictReturnsNilWhenKeepSettingIsOff(_, assert_eq)
    local db = Market.EnsureDB(nil)
    db.settings.keep = false
    local result = Tooltip.KeepVerdict(db, 2589, "guid", "unbound",
        keepVerdictSkillsDB(), nil,
        function(id) return "Bolt of Linen Cloth" end)
    assert_eq(result, nil, "keep setting off returns nil")
end

function tests.KeepVerdictReturnsNilWhenSkillsDBIsNil(_, assert_eq)
    withPaths(function()
        local db = Market.EnsureDB(nil)
        local result = Tooltip.KeepVerdict(db, 2589, "guid", "unbound",
            nil, nil,
            function(id) return "Bolt of Linen Cloth" end)
        assert_eq(result, nil, "nil skillsDB returns nil")
    end)
end

function tests.KeepVerdictReturnsNilWhenItemNameReturnsNil(_, assert_eq)
    withPaths(function()
        local db = Market.EnsureDB(nil)
        local result = Tooltip.KeepVerdict(db, 2589, "Player-6925-AAAA0001", "unbound",
            keepVerdictSkillsDB(), nil,
            function() return nil end)
        assert_eq(result, nil, "itemName returning nil returns nil")
    end)
end

function tests.KeepVerdictReturnsSendVerdict(_, assert_eq)
    withPaths(function()
        local db = Market.EnsureDB(nil)
        local result = Tooltip.KeepVerdict(db, 2589, "Player-6925-AAAA0001", "unbound",
            keepVerdictSkillsDB(), nil,
            function(id)
                if id == 2996 then return "Bolt of Linen Cloth" end
                return nil
            end)
        assert_eq(type(result), "table", "result is a table")
        assert_eq(result.kind, "send", "kind is send")
        assert_eq(result.to, "Tailor", "sent to the tailor")
        assert_eq(result.guid, "Player-6925-AAAA0002", "guid of the tailor")
        assert_eq(result.make, "Bolt of Linen Cloth", "crafted item name")
    end)
end

function tests.KeepVerdictDoesNotThrowWhenSkillsDBIsGarbage(_, assert_eq)
    withPaths(function()
        local db = Market.EnsureDB(nil)
        local ok, result = pcall(Tooltip.KeepVerdict, db, 2589, "guid", "unbound",
            "junk string", nil,
            function(id) return "Bolt of Linen Cloth" end)
        assert_eq(ok, true, "string skillsDB does not throw")
        assert_eq(result, nil, "string skillsDB returns nil")
    end)
    withPaths(function()
        local db = Market.EnsureDB(nil)
        local ok, result = pcall(Tooltip.KeepVerdict, db, 2589, "guid", "unbound",
            42, nil,
            function(id) return "Bolt of Linen Cloth" end)
        assert_eq(ok, true, "number skillsDB does not throw")
        assert_eq(result, nil, "number skillsDB returns nil")
    end)
end

-- Keep.Audit tests: the new pure function for /mehlomarket paths.
local Keep = marketNs.Keep

function tests.KeepAuditFinePaths(_, assert_eq)
    local paths = {
        build = "test",
        entries = {
            { prof = "Alchemy", recipe = "Elixir of Minor Force", out = 247755,
              from = 1, to = 11, r = { { id = 765, n = 1 }, { id = 3371, n = 1 } },
              src = "WH EX WHDB" },
        },
    }
    local problems = Keep.Audit(paths,
        function(id) return id end,
        function(id)
            if id == 247755 then return "Elixir of Minor Force" end
            return nil
        end)
    assert_eq(#problems, 0, "fine paths give no problems")
end

function tests.KeepAuditUnknownReagent(_, assert_eq)
    local paths = {
        build = "test",
        entries = {
            { prof = "Alchemy", recipe = "Bad Potion", out = 999,
              from = 1, to = 11, r = { { id = 777, n = 1 } },
              src = "WH WHDB" },
        },
    }
    local problems = Keep.Audit(paths,
        function(id)
            if id == 999 then return 999 end
            if id == 777 then return nil end
            return nil
        end,
        function(id)
            if id == 999 then return "Bad Potion" end
            return nil
        end)
    assert_eq(#problems, 1, "unknown reagent reported")
    assert_eq(string.find(problems[1], "777", 1, true) ~= nil, true,
        "the unknown reagent id is in the message")
end

function tests.KeepAuditNameMismatch(_, assert_eq)
    local paths = {
        build = "test",
        entries = {
            { prof = "Alchemy", recipe = "Wrong Name", out = 100,
              from = 1, to = 11, r = { { id = 10, n = 1 } },
              src = "WH WHDB" },
        },
    }
    local problems = Keep.Audit(paths,
        function(id)
            if id == 100 then return 100 end
            if id == 10 then return 10 end
            return nil
        end,
        function(id)
            if id == 100 then return "Right Name" end
            return nil
        end)
    assert_eq(#problems, 1, "name mismatch reported")
    assert_eq(string.find(problems[1], "Right Name", 1, true) ~= nil, true,
        "the actual name appears in the message")
end

function tests.KeepAuditGarbageInput(_, assert_eq)
    local ok1, result1 = pcall(Keep.Audit, nil, function() end, function() end)
    assert_eq(ok1, true, "nil paths does not error")
    assert_eq(#result1, 0, "nil paths returns empty list")

    local ok2, result2 = pcall(Keep.Audit, "junk", function() end, function() end)
    assert_eq(ok2, true, "string paths does not error")
    assert_eq(#result2, 0, "string paths returns empty list")

    local ok3, result3 = pcall(Keep.Audit, { entries = "junk" }, function() end, function() end)
    assert_eq(ok3, true, "table with non-table entries does not error")
    assert_eq(#result3, 0, "table with non-table entries returns empty list")

    local ok4, result4 = pcall(Keep.Audit, { entries = {} }, function() end, function() end)
    assert_eq(ok4, true, "empty entries does not error")
    assert_eq(#result4, 0, "empty entries returns empty list")
end

-- Settings.PanelNotes tests.
function tests.PanelNotesNeedsSkills(_, assert_eq)
    local lines = Settings.PanelNotes(nil, nil)
    assert_eq(#lines, 1, "nil snapshot gives one line")
    assert_eq(lines[1], "Needs Mehlo Skills to know what your other characters can craft",
        "the Needs Mehlo Skills line")
end

function tests.PanelNotesKnowsTwoCharacters(_, assert_eq)
    local snapshot = { known = 2 }
    local lines = Settings.PanelNotes(snapshot, nil)
    assert_eq(#lines, 1, "a snapshot with known=2 gives one line")
    assert_eq(lines[1], "Knows 2 characters' professions",
        "the two character line")
end

function tests.PanelNotesAddsBuildLine(_, assert_eq)
    local savedBuild = marketNs.Paths.build
    marketNs.Paths.build = "1.60.1"
    local snapshot = { known = 1 }
    local lines = Settings.PanelNotes(snapshot, "1.60.0")
    assert_eq(#lines, 2, "differing versions add a build line")
    assert_eq(lines[2], "Leveling data is for build 1.60.1",
        "build mismatch line")
    -- Same version: no build line.
    lines = Settings.PanelNotes(snapshot, "1.60.1")
    assert_eq(#lines, 1, "equal versions do not add a build line")
    marketNs.Paths.build = savedBuild
end

function tests.PanelNotesEqualVersionNoBuildLine(_, assert_eq)
    local savedBuild = marketNs.Paths.build
    marketNs.Paths.build = "2.0.0"
    local snapshot = { known = 5 }
    local lines = Settings.PanelNotes(snapshot, "2.0.0")
    assert_eq(#lines, 1, "equal versions: only the status line")
    assert_eq(lines[1], "Knows 5 characters' professions",
        "status line unchanged")
    marketNs.Paths.build = savedBuild
end

-- Settings.CompartmentLines with notes.
function tests.CompartmentLinesWithNotes(_, assert_eq)
    local db = Market.EnsureDB(nil)
    local notes = { "Note one", "Note two" }
    local lines = Settings.CompartmentLines(db, 1000, notes)
    assert_eq(#lines, 4, "appends two extra lines beyond the two defaults")
    assert_eq(lines[1].text, "Mehlo Market", "first is the addon name")
    assert_eq(lines[2].text, "Click Scan prices at the auction house to load prices",
        "second is the status")
    assert_eq(lines[3].text, "Note one", "third is the first note")
    assert_eq(lines[3].r, 0.6, "note reads grey")
    assert_eq(lines[4].text, "Note two", "fourth is the second note")
    assert_eq(lines[4].r, 0.6, "second note reads grey")
end

function tests.CompartmentLinesWithoutNotes(_, assert_eq)
    local db = Market.EnsureDB(nil)
    -- Without the third argument, the result is exactly what it was before.
    local lines = Settings.CompartmentLines(db, 1000)
    assert_eq(#lines, 2, "no notes: same two lines as before")
    assert_eq(lines[1].text, "Mehlo Market", "first is the addon name")
    assert_eq(lines[2].text, "Click Scan prices at the auction house to load prices",
        "second is the status")
    -- With nil explicitly passed.
    local linesNil = Settings.CompartmentLines(db, 1000, nil)
    assert_eq(#linesNil, 2, "nil notes: same two lines")
end

-- Settings.RegisterCategory with layout second return.
function tests.SettingsPanelWithNotesInitializers(_, assert_eq)
    local saved = _G.Settings
    local savedDB = marketNs.db
    local savedSkillsDB = _G.MehloSkillsDB
    local savedKeepSnapshot = marketNs.Keep.Snapshot
    local initializers = {}
    local category = { name = "Mehlo Market" }
    local layout = {
        AddInitializer = function(_, init)
            initializers[#initializers + 1] = init
        end,
    }
    _G.Settings = {
        RegisterVerticalLayoutCategory = function(name)
            return category, layout
        end,
        RegisterAddOnSetting = function() return {} end,
        CreateCheckbox = function() end,
        RegisterAddOnCategory = function() end,
    }
    _G.CreateSettingsListSectionHeaderInitializer = function(text)
        return { header = text }
    end
    marketNs.db = Market.EnsureDB(nil)
    -- The test computes notes from a fake snapshot so that RegisterCategory
    -- reads them through computeNotes rather than a stale panelNotes field.
    _G.MehloSkillsDB = nil
    marketNs.Keep.Snapshot = function()
        return { known = 2 }
    end
    local ok, err = pcall(Settings.RegisterCategory)
    _G.Settings = saved
    _G.CreateSettingsListSectionHeaderInitializer = nil
    _G.MehloSkillsDB = savedSkillsDB
    marketNs.Keep.Snapshot = savedKeepSnapshot
    marketNs.db = savedDB
    assert(ok, err)
    assert_eq(#initializers, 1, "one initializer added (status line, no build data)")
    assert_eq(initializers[1].header, "Knows 2 characters' professions",
        "first note initializer")
end

-- RegisterCategory with nil MehloSkillsDB computes notes on its own
-- without any prior OnCompartmentEnter call, and adds a header
-- initializer with the Needs Mehlo Skills text.
function tests.SettingsPanelNotesOnRegistrationWithoutSkills(_, assert_eq)
    local saved = _G.Settings
    local savedDB = marketNs.db
    local savedSkillsDB = _G.MehloSkillsDB
    local initializers = {}
    local category = { name = "Mehlo Market" }
    local layout = {
        AddInitializer = function(_, init)
            initializers[#initializers + 1] = init
        end,
    }
    _G.Settings = {
        RegisterVerticalLayoutCategory = function(name)
            return category, layout
        end,
        RegisterAddOnSetting = function() return {} end,
        CreateCheckbox = function() end,
        RegisterAddOnCategory = function() end,
    }
    _G.CreateSettingsListSectionHeaderInitializer = function(text)
        return { header = text }
    end
    _G.MehloSkillsDB = nil
    marketNs.db = Market.EnsureDB(nil)
    -- No prior OnCompartmentEnter call: computeNotes runs fresh.
    local ok, err = pcall(Settings.RegisterCategory)
    _G.Settings = saved
    _G.CreateSettingsListSectionHeaderInitializer = nil
    _G.MehloSkillsDB = savedSkillsDB
    marketNs.db = savedDB
    assert(ok, err)
    assert_eq(#initializers, 1, "one initializer for the Needs Mehlo Skills note")
    assert_eq(initializers[1].header,
        "Needs Mehlo Skills to know what your other characters can craft",
        "nil MehloSkillsDB produces the Needs Mehlo Skills line")
end

function tests.SettingsPanelNoLayoutStillWorks(_, assert_eq)
    local saved = _G.Settings
    local savedDB = marketNs.db
    local savedSkillsDB = _G.MehloSkillsDB
    local savedKeepSnapshot = marketNs.Keep.Snapshot
    local registered = {}
    local boxes = 0
    local added = false
    _G.Settings = {
        RegisterVerticalLayoutCategory = function(name)
            return { name = name }
        end,
        RegisterAddOnSetting = function(...)
            registered[#registered + 1] = { ... }
            return {}
        end,
        CreateCheckbox = function() boxes = boxes + 1 end,
        RegisterAddOnCategory = function() added = true end,
    }
    marketNs.db = Market.EnsureDB(nil)
    _G.MehloSkillsDB = nil
    marketNs.Keep.Snapshot = function()
        return nil
    end
    local ok, err = pcall(Settings.RegisterCategory)
    _G.Settings = saved
    _G.MehloSkillsDB = savedSkillsDB
    marketNs.Keep.Snapshot = savedKeepSnapshot
    marketNs.db = savedDB
    assert(ok, err)
    -- The existing checkbox test counts checkboxes; do not break it.
    assert_eq(boxes, 6, "six checkboxes even without layout")
    assert_eq(added, true, "the category is added")
end

return tests
