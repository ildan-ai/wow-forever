local ns = ...

-- CatchesWindow.lua paints the catches window: it turns zone summaries into
-- flat lines, builds the footer text and names the header. Data and Catches
-- are loaded into a fresh namespace so every test reads a clean module.
local fish = {}
local dataChunk = loadfile("MehloFishing/Data.lua")
assert(dataChunk, "cannot load MehloFishing/Data.lua")
dataChunk("MehloFishing", fish)
assert(type(fish.Data) == "table", "Data.lua did not define ns.Data")

local catchesChunk = loadfile("MehloFishing/Catches.lua")
assert(catchesChunk, "cannot load MehloFishing/Catches.lua")
catchesChunk("MehloFishing", fish)
assert(type(fish.Catches) == "table", "Catches.lua did not define ns.Catches")

local barChunk = loadfile("MehloFishing/Bar.lua")
assert(barChunk, "cannot load MehloFishing/Bar.lua")
barChunk("MehloFishing", fish)
assert(type(fish.Bar) == "table", "Bar.lua did not define ns.Bar")

local windowChunk = loadfile("MehloFishing/CatchesWindow.lua")
assert(windowChunk, "cannot load MehloFishing/CatchesWindow.lua")
windowChunk("MehloFishing", fish)
assert(type(fish.CatchesWindow) == "table", "CatchesWindow.lua did not define ns.CatchesWindow")

local Data = fish.Data
local Catches = fish.Catches
local Window = fish.CatchesWindow

return {
    -- PriceFn answers nil when the market addon has not exposed its api yet.
    price_fn_nil_without_market_api = function(_, assert_eq)
        local saved = _G.MehloMarket_BuyPriceFor
        _G.MehloMarket_BuyPriceFor = nil
        assert_eq(Window.PriceFn(6291), nil)
        _G.MehloMarket_BuyPriceFor = saved
    end,

    -- PriceFn passes straight through to the stubbed market lookup.
    price_fn_passes_through_to_stub = function(_, assert_eq)
        local saved = _G.MehloMarket_BuyPriceFor
        _G.MehloMarket_BuyPriceFor = function(itemID)
            return 107
        end
        assert_eq(Window.PriceFn(6291), 107)
        _G.MehloMarket_BuyPriceFor = saved
    end,

    -- Lines keeps one header line, then one row per item in count order, then
    -- a sum line. The client money formatter is removed so MoneyText uses its
    -- plain fallback strings, exactly as this test checks them.
    lines_orders_zone_rows_and_sums = function(_, assert_eq)
        local savedMoney = _G.GetMoneyString
        _G.GetMoneyString = nil
        local db = Data.EnsureDB(nil)
        Catches.Record(db, "G1", "Orgrimmar", 6291, 12, 900)
        Catches.Record(db, "G1", "Durotar", 6291, 1, 600)
        local priceFn = function(itemID)
            if itemID == 6291 then
                return { unit = 107, seen = 800 }
            end
            return nil
        end
        local zones = Catches.Zones(db, "G1", priceFn, 1000)
        local nameOf = function(itemID)
            if itemID == 6291 then
                return "Raw Brilliant Smallfish"
            end
            return nil
        end
        local lines = Window.Lines(zones, nameOf)
        -- Durotar sorts first: one header, one row, one sum.
        assert_eq(lines[1].kind, "zone")
        assert_eq(lines[1].text, "Durotar")
        assert_eq(lines[2].kind, "row")
        assert_eq(lines[2].text, "Raw Brilliant Smallfish x1")
        assert_eq(lines[3].kind, "sum")
        assert_eq(lines[3].text, "1 fish")
        -- Orgrimmar next: twelve priced fish, then its sum.
        assert_eq(lines[4].kind, "zone")
        assert_eq(lines[4].text, "Orgrimmar")
        assert_eq(lines[5].kind, "row")
        assert_eq(lines[5].text, "Raw Brilliant Smallfish x12")
        assert_eq(lines[5].each, "1s 7c")
        assert_eq(lines[5].total, "12g 84c")
        assert_eq(lines[6].kind, "sum")
        assert_eq(lines[6].text, "12 fish")
        assert_eq(lines[6].total, "12g 84c")
        _G.GetMoneyString = savedMoney
    end,

    -- An unpriced row shows empty each and total cells instead of zeros.
    lines_unpriced_row_has_empty_money = function(_, assert_eq)
        local savedMoney = _G.GetMoneyString
        _G.GetMoneyString = nil
        local db = Data.EnsureDB(nil)
        Catches.Record(db, "G1", "Z", 6291, 5, 100)
        local zones = Catches.Zones(db, "G1", nil, 1000)
        local lines = Window.Lines(zones, nil)
        assert_eq(lines[1].kind, "zone")
        assert_eq(lines[1].text, "Z")
        assert_eq(lines[2].kind, "row")
        assert_eq(lines[2].text, "item 6291 x5")
        assert_eq(lines[2].each, "")
        assert_eq(lines[2].total, "")
        assert_eq(lines[3].kind, "sum")
        assert_eq(lines[3].text, "5 fish")
        assert_eq(lines[3].total, "")
        _G.GetMoneyString = savedMoney
    end,

    -- No zones means no footer at all; the empty body replaces it.
    footer_nil_without_zones = function(_, assert_eq)
        assert_eq(Window.Footer({}, 1000), nil)
        assert_eq(Window.Footer(nil, 1000), nil)
    end,

    -- A priced zone quotes the oldest scan age, one day old here.
    footer_priced_quotes_scan_age = function(_, assert_eq)
        local now = 200000
        local zones = { { zone = "Z", fish = 1, total = 107, oldestSeen = now - 86400 } }
        assert_eq(
            Window.Footer(zones, now),
            "Valued at the lowest buyout from the last scan (1d ago)."
        )
    end,

    -- Catches but no prices anywhere waits for the first market scan.
    footer_unpriced_waits_for_scan = function(_, assert_eq)
        local zones = { { zone = "Z", fish = 3 } }
        assert_eq(
            Window.Footer(zones, 200000),
            "No prices yet. Mehlo Market fills them in after a scan."
        )
    end,

    -- Header pairs the display name with the level part and you flag.
    header_with_level_and_you = function(_, assert_eq)
        local name, suffix = Window.Header({ name = "Mehl", surname = "Oc", level = 20 }, true)
        assert_eq(name, "Mehl Oc")
        assert_eq(suffix, " (20) (you)")
    end,

    -- Without a usable record the name falls back to Unknown.
    header_unknown_record = function(_, assert_eq)
        local name, suffix = Window.Header(nil, false)
        assert_eq(name, "Unknown")
        assert_eq(suffix, "")
    end,

    -- The empty body lines read exactly like this.
    empty_lines_exact = function(_, assert_eq)
        assert_eq(Window.EMPTY_LINES[1], "No catches yet.")
        assert_eq(Window.EMPTY_LINES[2], "Counting starts with your first fish.")
    end,
}