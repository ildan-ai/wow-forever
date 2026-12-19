local ns = ...

-- Api.lua is a pure module, but Data.lua and Paths.lua load with it and
-- CreateFrame is stubbed the same way the other MehloMarket tests do so
-- the load pattern stays consistent.
_G.CreateFrame = function()
    return { RegisterEvent = function() end, SetScript = function() end }
end

local apiNs = {}
for _, file in ipairs({ "MehloMarket/Data.lua", "MehloMarket/Paths.lua", "MehloMarket/Api.lua" }) do
    local chunk = loadfile(file)
    assert(chunk, "cannot load " .. file)
    chunk("MehloMarket", apiNs)
end
assert(type(apiNs.Market) == "table", "Data.lua did not define ns.Market")
assert(type(apiNs.Paths) == "table", "Paths.lua did not define ns.Paths")
assert(type(apiNs.Api) == "table", "Api.lua did not define ns.Api")

-- Restore CreateFrame so other tests see a clean world.
_G.CreateFrame = nil

local Api = apiNs.Api
local Paths = apiNs.Paths

-- A raw price entry shaped like what the scanner saves, under the
-- numeric item id key the market code uses.
local function makeDB()
    return {
        prices = {
            [765] = { unit = 120, seen = 100000, auctions = 3, history = {} },
        },
    }
end

local tests = {}

function tests.steps_for_alchemy(_, assert_eq)
    -- Count the Alchemy entries here so the test does not hardcode the
    -- size of the curated list.
    local n = 0
    for _, entry in ipairs(Paths.entries) do
        if entry.prof == "Alchemy" then
            n = n + 1
        end
    end
    local list = Api.StepsFor("Alchemy")
    assert_eq(#list, n, "one step per Alchemy entry, in table order")
    local first = list[1]
    assert_eq(first.recipe, "Elixir of Minor Force", "first Alchemy entry")
    assert_eq(first.out, 247755, "first step output id")
    assert_eq(first.from, 1, "first step starts at skill 1")
    assert_eq(first.to, 11, "first step ends at skill 11")
    assert_eq(first.r[1].id, 765, "first reagent is the herb")
    assert_eq(first.r[1].n, 1, "one herb per craft")
    assert_eq(first.r[2].id, 3371, "second reagent is the vial")
    -- The route must never ask for a lower skill than the step before.
    local prevFrom = list[1].from
    for i = 2, #list do
        assert_eq(list[i].from >= prevFrom, true, "from values never decrease at step " .. i)
        prevFrom = list[i].from
    end
end

function tests.steps_for_fresh_copy(_, assert_eq)
    local list = Api.StepsFor("Alchemy")
    -- Mutate the returned copy everywhere a shared table would show.
    list[1].recipe = "x"
    list[1].r[1].n = 99
    list[1].r[2] = nil
    local again = Api.StepsFor("Alchemy")
    assert_eq(again[1].recipe, "Elixir of Minor Force", "recipe is not shared with the caller")
    assert_eq(again[1].r[1].n, 1, "reagent counts are deep copied")
    assert_eq(again[1].r[2].id, 3371, "removing a reagent from the copy leaves the source intact")
    -- The curated list itself must never be the object that changed.
    for _, entry in ipairs(Paths.entries) do
        if entry.prof == "Alchemy" then
            assert_eq(entry.r[1].n, 1, "first Alchemy entry in Paths is untouched")
            break
        end
    end
end

function tests.steps_for_bad_input(_, assert_eq)
    -- Anything that is not a profession string, and any string that
    -- matches no entry, yields nil without raising.
    local values = { 5, true, {}, "", "Nope", "alchemy", "Herbalism" }
    local ok, result = pcall(Api.StepsFor, nil)
    assert_eq(ok, true, "nil argument does not throw")
    assert_eq(result, nil, "nil argument returns nil")
    for i = 1, #values do
        local ok2, result2 = pcall(Api.StepsFor, values[i])
        assert_eq(ok2, true, "argument " .. i .. " does not throw")
        assert_eq(result2, nil, "argument " .. i .. " returns nil")
    end
end

function tests.buy_price_fresh(_, assert_eq)
    local db = makeDB()
    local price = Api.BuyPrice(db, 765, 100060)
    assert_eq(type(price), "table", "a fresh price returns a table")
    assert_eq(price.unit, 120, "unit comes from the saved entry")
    assert_eq(price.seen, 100000, "seen comes from the saved entry")
    -- Exactly unit and seen, so callers cannot depend on extra fields.
    local count = 0
    for _ in pairs(price) do
        count = count + 1
    end
    assert_eq(count, 2, "the result carries only unit and seen")
end

function tests.buy_price_stale(_, assert_eq)
    local db = makeDB()
    local recent = apiNs.Market.RECENT_SECONDS
    -- Seen plus RECENT_SECONDS is still recent; one second more is not.
    local fresh = Api.BuyPrice(db, 765, 100000 + recent)
    assert_eq(type(fresh), "table", "a price at the recency boundary still counts")
    assert_eq(fresh.unit, 120, "unit is unchanged at the boundary")
    assert_eq(Api.BuyPrice(db, 765, 100000 + recent + 1), nil, "a price older than the window is stale")
    assert_eq(Api.BuyPrice(db, 766, 100060), nil, "an item with no saved price returns nil")
end

function tests.buy_price_bad_input(_, assert_eq)
    local db = makeDB()
    -- Every invalid combination must return nil, never raise, so the
    -- global wrapper can rely on pcall alone.
    local itemIDs = { "765", 0, -5, 1.5, true }
    local ok, result = pcall(Api.BuyPrice, db, nil, 100060)
    assert_eq(ok, true, "nil itemID does not throw")
    assert_eq(result, nil, "nil itemID returns nil")
    for i = 1, #itemIDs do
        local ok2, result2 = pcall(Api.BuyPrice, db, itemIDs[i], 100060)
        assert_eq(ok2, true, "itemID " .. i .. " does not throw")
        assert_eq(result2, nil, "itemID " .. i .. " returns nil")
    end
    local dbs = { "x", 5, {}, { prices = "x" } }
    local ok3, result3 = pcall(Api.BuyPrice, nil, 765, 100060)
    assert_eq(ok3, true, "nil db does not throw")
    assert_eq(result3, nil, "nil db returns nil")
    for i = 1, #dbs do
        local ok4, result4 = pcall(Api.BuyPrice, dbs[i], 765, 100060)
        assert_eq(ok4, true, "db " .. i .. " does not throw")
        assert_eq(result4, nil, "db " .. i .. " returns nil")
    end
    local ok5, result5 = pcall(Api.BuyPrice, db, 765, nil)
    assert_eq(ok5, true, "nil now does not throw")
    assert_eq(result5, nil, "nil now returns nil")
    local ok6, result6 = pcall(Api.BuyPrice, db, 765, "x")
    assert_eq(ok6, true, "string now does not throw")
    assert_eq(result6, nil, "string now returns nil")
    -- A zero unit is not a price, and neither is a string one.
    db.prices[767] = { unit = 0, seen = 100000 }
    db.prices[768] = { unit = "5", seen = 100000 }
    assert_eq(Api.BuyPrice(db, 767, 100060), nil, "unit 0 is not a price above 0")
    assert_eq(Api.BuyPrice(db, 768, 100060), nil, "a string unit is not a number")
end

function tests.buy_price_fresh_each_call(_, assert_eq)
    local db = makeDB()
    local first = Api.BuyPrice(db, 765, 100060)
    local second = Api.BuyPrice(db, 765, 100060)
    -- The caller may own and mutate its result: the next call and the
    -- saved entry must not see the change.
    first.unit = 1
    assert_eq(second.unit, 120, "the second call returns its own fresh table")
    assert_eq(db.prices[765].unit, 120, "the saved entry keeps its unit")
end

function tests.globals_answer(_, assert_eq)
    -- Save the globals this test touches so other tests see a clean
    -- world no matter how far it gets.
    local savedTime = _G.time
    local savedDB = _G.MehloMarketDB
    local savedNsDB = apiNs.db
    apiNs.db = nil
    _G.time = function() return 100060 end
    _G.MehloMarketDB = { prices = { [765] = { unit = 120, seen = 100000, auctions = 3, history = {} } } }
    assert_eq(type(_G.MehloMarket_LevelingStepsFor), "function", "the global is set at load time")
    local list = _G.MehloMarket_LevelingStepsFor("Alchemy")
    assert_eq(type(list), "table", "a known profession returns steps")
    assert_eq(list[1].recipe, "Elixir of Minor Force", "the wrapper serves the same steps")
    assert_eq(_G.MehloMarket_LevelingStepsFor(nil), nil, "a bad profession returns nil")
    local price = _G.MehloMarket_BuyPriceFor(765)
    assert_eq(type(price), "table", "a priced item returns a price table")
    assert_eq(price.unit, 120, "the wrapper reads the saved price")
    assert_eq(_G.MehloMarket_BuyPriceFor(0), nil, "itemID 0 is not a real item")
    -- Push time past the recency window: the same price is now stale.
    _G.time = function() return 100000 + apiNs.Market.RECENT_SECONDS + 5 end
    assert_eq(_G.MehloMarket_BuyPriceFor(765), nil, "a stale price answers nil")
    _G.time = savedTime
    _G.MehloMarketDB = savedDB
    apiNs.db = savedNsDB
end

function tests.sale_value_after_cut(_, assert_eq)
    local db = makeDB()
    -- The sale value is what the seller keeps after the 5 percent cut.
    local sale = Api.SaleValue(db, 765, 100060)
    assert_eq(type(sale), "table", "a fresh price returns a table")
    assert_eq(sale.unit, 114, "120 minus the cut is 114")
    assert_eq(sale.seen, 100000, "seen comes from the saved entry")
    local count = 0
    for _ in pairs(sale) do
        count = count + 1
    end
    assert_eq(count, 2, "the result carries only unit and seen")
    db.prices[770] = { unit = 1000, seen = 100000 }
    local big = Api.SaleValue(db, 770, 100060)
    assert_eq(big.unit, 950, "1000 minus the cut is 950")
    -- A net of 0 is not a price above 0, so nothing can be answered.
    db.prices[771] = { unit = 1, seen = 100000 }
    assert_eq(Api.SaleValue(db, 771, 100060), nil, "a unit of 1 nets 0 and is refused")
    local recent = apiNs.Market.RECENT_SECONDS
    assert_eq(Api.SaleValue(db, 765, 100000 + recent + 1), nil, "a stale price returns nil")
end

function tests.sale_value_bad_input(_, assert_eq)
    local db = makeDB()
    -- Same validation as BuyPrice, so the sale wrapper is just as safe.
    local itemIDs = { "765", 0, -5, 1.5, true }
    local ok, result = pcall(Api.SaleValue, db, nil, 100060)
    assert_eq(ok, true, "nil itemID does not throw")
    assert_eq(result, nil, "nil itemID returns nil")
    for i = 1, #itemIDs do
        local ok2, result2 = pcall(Api.SaleValue, db, itemIDs[i], 100060)
        assert_eq(ok2, true, "itemID " .. i .. " does not throw")
        assert_eq(result2, nil, "itemID " .. i .. " returns nil")
    end
    local dbs = { "x", 5, {}, { prices = "x" } }
    local ok3, result3 = pcall(Api.SaleValue, nil, 765, 100060)
    assert_eq(ok3, true, "nil db does not throw")
    assert_eq(result3, nil, "nil db returns nil")
    for i = 1, #dbs do
        local ok4, result4 = pcall(Api.SaleValue, dbs[i], 765, 100060)
        assert_eq(ok4, true, "db " .. i .. " does not throw")
        assert_eq(result4, nil, "db " .. i .. " returns nil")
    end
    local ok5, result5 = pcall(Api.SaleValue, db, 765, nil)
    assert_eq(ok5, true, "nil now does not throw")
    assert_eq(result5, nil, "nil now returns nil")
    local ok6, result6 = pcall(Api.SaleValue, db, 765, "x")
    assert_eq(ok6, true, "string now does not throw")
    assert_eq(result6, nil, "string now returns nil")
    db.prices[767] = { unit = 0, seen = 100000 }
    db.prices[768] = { unit = "5", seen = 100000 }
    assert_eq(Api.SaleValue(db, 767, 100060), nil, "unit 0 is not a price above 0")
    assert_eq(Api.SaleValue(db, 768, 100060), nil, "a string unit is not a number")
end

function tests.sale_global_answers(_, assert_eq)
    -- Same global setup as the buy wrapper test, so the two wrappers
    -- are proven to behave alike.
    local savedTime = _G.time
    local savedDB = _G.MehloMarketDB
    local savedNsDB = apiNs.db
    apiNs.db = nil
    _G.time = function() return 100060 end
    _G.MehloMarketDB = { prices = { [765] = { unit = 120, seen = 100000, auctions = 3, history = {} } } }
    local sale = _G.MehloMarket_SaleValueFor(765)
    assert_eq(type(sale), "table", "a priced item returns a sale table")
    assert_eq(sale.unit, 114, "the wrapper reports the net price")
    assert_eq(_G.MehloMarket_SaleValueFor(0), nil, "itemID 0 is not a real item")
    _G.time = function() return 100000 + apiNs.Market.RECENT_SECONDS + 5 end
    assert_eq(_G.MehloMarket_SaleValueFor(765), nil, "a stale price answers nil")
    _G.time = savedTime
    _G.MehloMarketDB = savedDB
    apiNs.db = savedNsDB
end

return tests
