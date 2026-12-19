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

function tests.compare_shows_when_rule_met(_, assert_eq)
    local r = CheapestWay.Compare({ spend = 10000, back = 5000 }, { spend = 7000, back = 5000 })
    assert_eq(r ~= nil, true, "expected a result")
    assert_eq(r.show, true, "show")
    assert_eq(r.savePct, 0.30, "savePct")
    assert_eq(r.saveCopper, 3000, "saveCopper")
end

function tests.compare_hides_when_under_10pct(_, assert_eq)
    local r = CheapestWay.Compare({ spend = 10000, back = 5000 }, { spend = 9500, back = 5000 })
    assert_eq(r ~= nil, true, "expected a result")
    assert_eq(r.show, false, "show")
end

function tests.compare_hides_when_under_1s(_, assert_eq)
    local r = CheapestWay.Compare({ spend = 1000, back = 500 }, { spend = 950, back = 500 })
    assert_eq(r ~= nil, true, "expected a result")
    assert_eq(r.show, false, "show")
end

function tests.compare_hides_when_back_loss_exceeds_save(_, assert_eq)
    local r = CheapestWay.Compare({ spend = 10000, back = 5000 }, { spend = 8000, back = 2000 })
    assert_eq(r ~= nil, true, "expected a result")
    assert_eq(r.show, false, "show")
end

function tests.compare_shows_when_no_back(_, assert_eq)
    local r = CheapestWay.Compare({ spend = 10000 }, { spend = 7000 })
    assert_eq(r ~= nil, true, "expected a result")
    assert_eq(r.show, true, "show")
end

function tests.compare_nil_on_bad_input(_, assert_eq)
    assert_eq(CheapestWay.Compare(nil, { spend = 100 }), nil, "nil route")
    assert_eq(CheapestWay.Compare({ spend = 100 }, nil), nil, "nil alt")
    assert_eq(CheapestWay.Compare("x", { spend = 100 }), nil, "non-table route")
    assert_eq(CheapestWay.Compare({ spend = 0 }, { spend = 100 }), nil, "zero spend")
    assert_eq(CheapestWay.Compare({ spend = -5 }, { spend = 100 }), nil, "negative spend")
end

function tests.craft_cost_with_buy_only(_, assert_eq)
    local r = CheapestWay.CraftCost({ stock = {}, price = function() return { unit = 5 } end },
        { { id = 1, n = 10 } })
    assert_eq(r.mats, 50, "mats")
end

function tests.craft_cost_with_held(_, assert_eq)
    local r = CheapestWay.CraftCost(
        { stock = { [1] = 5 }, price = function() return { unit = 5 } end },
        { { id = 1, n = 10 } })
    assert_eq(r.mats, 25, "mats")
end

function tests.craft_cost_stock_missing(_, assert_eq)
    local r = CheapestWay.CraftCost(
        { stock = { [1] = 99 }, stockMissing = true, price = function() return { unit = 5 } end },
        { { id = 1, n = 5 } })
    assert_eq(r.mats, 25, "mats")
end

function tests.craft_cost_no_price(_, assert_eq)
    local r = CheapestWay.CraftCost({ stock = {}, price = function() return nil end },
        { { id = 1, n = 10 } })
    assert_eq(r.mats, nil, "mats")
end

function tests.craft_cost_with_output_sale(_, assert_eq)
    local r = CheapestWay.CraftCost(
        { stock = {}, price = function() return { unit = 5 } end,
          saleValue = function() return 200 end },
        { { id = 1, n = 10 } }, 100, 2)
    assert_eq(r.ret, 400, "ret")
    assert_eq(r.retKnown, true, "retKnown")
end

function tests.return_value_sale_only(_, assert_eq)
    local r = CheapestWay.ReturnValue({ saleValue = function() return 500 end }, 100, 2)
    assert_eq(r ~= nil, true, "expected a result")
    assert_eq(r.sale, 1000, "sale")
end

function tests.return_value_nil_when_nothing(_, assert_eq)
    local r = CheapestWay.ReturnValue({ saleValue = function() return nil end }, 100, 2)
    assert_eq(r, nil, "expected nil when both sale and disenchant are unknown")
end

-- Fixture: a simple Blacksmithing profession with one learned orange recipe
local function testSkills()
    return { characters = { G1 = { name = "Mehl", surname = "Oc", professions = {
        Blacksmithing = { skill = 100, max = 200, recipes = {
            { recipeID = 3, name = "Rough Bronze Leggings", learned = true, diff = 0,
              out = 3000, makes = 1, r = { { id = 2841, qty = 5 }, { id = 2840, qty = 2 } } },
            { recipeID = 4, name = "Yellow recipe", learned = true, diff = 1,
              out = 3001, makes = 1, r = { { id = 2841, qty = 3 } } },
        }},
    }}}}
end

function tests.alternatives_finds_orange_cheaper(_, assert_eq)
    local pick = {
        guid = "G1", profession = "Blacksmithing",
        steps = {{
            from = 100, to = 110, recipe = "Heavy Grinding Stone", out = 2000, makes = 1,
            needs = {{ item = 2835, need = 50 }}
        }}
    }
    local priceFn = function(id)
        if id == 2835 then return { unit = 10 } end  -- Rough Stone 10c
        if id == 2841 then return { unit = 5 } end   -- Bronze Bar 5c
        if id == 2840 then return { unit = 3 } end   -- Copper Bar 3c
        return nil
    end
    local saleFn = function(id)
        if id == 2000 then return 50 end   -- Heavy Grinding Stone sale 50c
        if id == 3000 then return 40 end   -- Bronze Leggings sale 40c
        return nil
    end
    local alts = CheapestWay.Alternatives(pick, testSkills(), priceFn, saleFn)
    -- Route: 50 Rough Stone * 10c = 500c, sells back 50c * 10 span * 1 makes = 500c
    -- Alt: Bronze Leggings: 5*5c + 2*3c = 31c per craft * 10 span = 310c, sells back 40c * 10 = 400c
    -- Save = 500 - 310 = 190c (38 percent), backLoss = 500 - 400 = 100, save - backLoss = 90 >= 0
    -- So show=true
    assert_eq(type(alts), "table", "returns a table")
    local alt = alts[100]
    assert_eq(alt ~= nil, true, "found alternative for step 100")
    assert_eq(alt.show, true, "shows as cheaper")
    assert_eq(alt.recipe, "Rough Bronze Leggings", "correct recipe name")
end

function tests.alternatives_no_learned_orange(_, assert_eq)
    local ns_empty = { characters = { G1 = { name = "X", professions = {
        Blacksmithing = { skill = 100, max = 200, recipes = {
            { recipeID = 1, name = "Grey thing", learned = true, diff = 3, out = 99, r = {{ id=1, qty=1 }} },
        }},
    }}}}
    local pick = {
        guid = "G1", profession = "Blacksmithing",
        steps = {{ from = 100, to = 110, recipe = "Step", needs = {{ item = 1, need = 10 }} }}
    }
    local alts = CheapestWay.Alternatives(pick, ns_empty, function() return { unit = 5 } end, function() end)
    assert_eq(type(alts), "table", "returns a table")
    assert_eq(alts[100], nil, "no alt for grey-only recipes")
end

function tests.alternatives_nil_on_bad_input(_, assert_eq)
    assert_eq(type(CheapestWay.Alternatives({}, {})), "table", "empty pick gives empty table")
    assert_eq(type(CheapestWay.Alternatives(nil, {})), "table", "nil pick gives empty table")
end

return tests
