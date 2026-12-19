-- Tests for MehloSkills/CheapestWay.lua. The module is pure, so it loads
-- with no game client stubs at all: loadfile it, hand it a namespace, and
-- call the functions with plain tables and functions.

local ns = ...
local tests = {}

local chunk = loadfile("MehloSkills/CheapestWay.lua")
assert(chunk, "cannot load MehloSkills/CheapestWay.lua")
chunk("MehloSkills", ns)
local CheapestWay = ns.CheapestWay
assert(type(CheapestWay) == "table", "CheapestWay.lua did not define ns.CheapestWay")

function tests.compare_shows_when_rule_met()
    local r = CheapestWay.Compare({ spend = 10000, back = 5000 }, { spend = 7000, back = 5000 })
    assert_eq(r ~= nil, true, "expected a result")
    assert_eq(r.show, true, "show")
    assert_eq(r.savePct, 0.30, "savePct")
    assert_eq(r.saveCopper, 3000, "saveCopper")
end

function tests.compare_hides_when_under_10pct()
    local r = CheapestWay.Compare({ spend = 10000, back = 5000 }, { spend = 9500, back = 5000 })
    assert_eq(r ~= nil, true, "expected a result")
    assert_eq(r.show, false, "show")
end

function tests.compare_hides_when_under_1s()
    local r = CheapestWay.Compare({ spend = 1000, back = 500 }, { spend = 950, back = 500 })
    assert_eq(r ~= nil, true, "expected a result")
    assert_eq(r.show, false, "show")
end

function tests.compare_hides_when_back_loss_exceeds_save()
    local r = CheapestWay.Compare({ spend = 10000, back = 5000 }, { spend = 8000, back = 2000 })
    assert_eq(r ~= nil, true, "expected a result")
    assert_eq(r.show, false, "show")
end

function tests.compare_shows_when_no_back()
    local r = CheapestWay.Compare({ spend = 10000 }, { spend = 7000 })
    assert_eq(r ~= nil, true, "expected a result")
    assert_eq(r.show, true, "show")
end

function tests.compare_nil_on_bad_input()
    assert_eq(CheapestWay.Compare(nil, { spend = 100 }), nil, "nil route")
    assert_eq(CheapestWay.Compare({ spend = 100 }, nil), nil, "nil alt")
    assert_eq(CheapestWay.Compare("x", { spend = 100 }), nil, "non-table route")
    assert_eq(CheapestWay.Compare({ spend = 0 }, { spend = 100 }), nil, "zero spend")
    assert_eq(CheapestWay.Compare({ spend = -5 }, { spend = 100 }), nil, "negative spend")
end

function tests.craft_cost_with_buy_only()
    local r = CheapestWay.CraftCost({ stock = {}, price = function() return { unit = 5 } end },
        { { id = 1, n = 10 } })
    assert_eq(r.mats, 50, "mats")
end

function tests.craft_cost_with_held()
    local r = CheapestWay.CraftCost(
        { stock = { [1] = 5 }, price = function() return { unit = 5 } end },
        { { id = 1, n = 10 } })
    assert_eq(r.mats, 25, "mats")
end

function tests.craft_cost_stock_missing()
    local r = CheapestWay.CraftCost(
        { stock = { [1] = 99 }, stockMissing = true, price = function() return { unit = 5 } end },
        { { id = 1, n = 5 } })
    assert_eq(r.mats, 25, "mats")
end

function tests.craft_cost_no_price()
    local r = CheapestWay.CraftCost({ stock = {}, price = function() return nil end },
        { { id = 1, n = 10 } })
    assert_eq(r.mats, nil, "mats")
end

function tests.craft_cost_with_output_sale()
    local r = CheapestWay.CraftCost(
        { stock = {}, price = function() return { unit = 5 } end,
          saleValue = function() return 200 end },
        { { id = 1, n = 10 } }, 100, 2)
    assert_eq(r.ret, 400, "ret")
    assert_eq(r.retKnown, true, "retKnown")
end

function tests.return_value_sale_only()
    local r = CheapestWay.ReturnValue({ saleValue = function() return 500 end }, 100, 2)
    assert_eq(r ~= nil, true, "expected a result")
    assert_eq(r.sale, 1000, "sale")
end

function tests.return_value_nil_when_nothing()
    local r = CheapestWay.ReturnValue({ saleValue = function() return nil end }, 100, 2)
    assert_eq(r, nil, "expected nil when both sale and disenchant are unknown")
end

return tests
