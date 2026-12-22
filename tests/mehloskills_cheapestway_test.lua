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

-- PartCost: make-or-buy for a single reagent.

local function partRecipes()
    return {
        { recipeID = 10, name = "Bronze Bar", learned = true, diff = 1,
          out = 2841, makes = 2, r = { { id = 2840, qty = 1 }, { id = 2842, qty = 1 } } },
        { recipeID = 11, name = "Unlearned bars", learned = false, diff = 0,
          out = 2843, makes = 1, r = { { id = 2840, qty = 1 } } },
    }
end

local function partPrices(id)
    if id == 2841 then return { unit = 230 } end  -- Bronze Bar buy 2s 30c
    if id == 2840 then return { unit = 50 } end   -- Copper Bar 50c
    if id == 2842 then return { unit = 60 } end   -- Tin Bar 60c
    return nil
end

function tests.part_cost_crafts_cheaper_per_unit(_, assert_eq)
    local part = CheapestWay.PartCost(2841, partRecipes(), partPrices)
    assert_eq(part ~= nil, true, "expected a result")
    assert_eq(part.craftCost, 110, "craftCost per craft")
    assert_eq(part.craftName, "Bronze Bar", "craftName")
    assert_eq(part.perUnit, 55, "perUnit")
    assert_eq(part.buyCost, 230, "buyCost")
    assert_eq(part.makes, 2, "makes")
end

function tests.part_cost_nil_when_no_learned_recipe(_, assert_eq)
    assert_eq(CheapestWay.PartCost(2843, partRecipes(), partPrices), nil, "unlearned recipe ignored")
    assert_eq(CheapestWay.PartCost(9999, partRecipes(), partPrices), nil, "unknown item")
end

function tests.part_cost_nil_on_missing_prices(_, assert_eq)
    assert_eq(CheapestWay.PartCost(2841, partRecipes(), function() return nil end),
        nil, "missing buy price")
    assert_eq(CheapestWay.PartCost(2841, partRecipes(), function(id)
        if id == 2842 then return nil end
        return { unit = 10 }
    end), nil, "missing reagent price")
end

function tests.part_cost_nil_on_bad_input(_, assert_eq)
    assert_eq(CheapestWay.PartCost(nil, partRecipes(), partPrices), nil, "nil item")
    assert_eq(CheapestWay.PartCost(2841, nil, partPrices), nil, "nil recipes")
    assert_eq(CheapestWay.PartCost(2841, partRecipes(), nil), nil, "nil priceFn")
end

-- Alternatives: parts on the best alternative.

-- Same blacksmithing fixture, plus a learned Bronze Bar recipe that is
-- yellow (diff 1) so it crafts a reagent but never competes as an
-- alternative itself.
local function testSkillsWithParts()
    local skills = testSkills()
    local recipes = skills.characters.G1.professions.Blacksmithing.recipes
    recipes[#recipes + 1] = {
        recipeID = 12, name = "Bronze Bar", learned = true, diff = 1,
        out = 2841, makes = 2, r = { { id = 2840, qty = 1 }, { id = 2842, qty = 1 } },
    }
    return skills
end

local function partsPriceFn(id)
    if id == 2835 then return { unit = 10 } end
    if id == 2841 then return { unit = 230 } end
    if id == 2840 then return { unit = 50 } end
    if id == 2842 then return { unit = 60 } end
    return nil
end

local function partsSaleFn(id)
    if id == 2000 then return 50 end
    if id == 3000 then return 40 end
    return nil
end

local function partsPick()
    return {
        guid = "G1", profession = "Blacksmithing",
        steps = {{
            from = 100, to = 110, recipe = "Heavy Grinding Stone", out = 2000, makes = 1,
            needs = {{ item = 2835, need = 50 }}
        }}
    }
end

function tests.alternatives_attaches_cheaper_parts(_, assert_eq)
    local alts = CheapestWay.Alternatives(partsPick(), testSkillsWithParts(),
        partsPriceFn, partsSaleFn)
    local alt = alts[100]
    assert_eq(alt ~= nil, true, "found alternative")
    assert_eq(type(alt.parts), "table", "parts attached")
    assert_eq(#alt.parts, 1, "only Bronze Bar is craftable")
    local part = alt.parts[1]
    assert_eq(part.itemId, 2841, "itemId")
    assert_eq(part.name, "Bronze Bar", "name")
    assert_eq(part.buyCost, 230, "buyCost")
    assert_eq(part.craftCost, 55, "craftCost per unit")
    assert_eq(part.makes, 2, "makes")
end

function tests.alternatives_no_parts_without_craftable_reagent(_, assert_eq)
    local alts = CheapestWay.Alternatives(partsPick(), testSkills(), partsPriceFn, partsSaleFn)
    local alt = alts[100]
    assert_eq(alt ~= nil, true, "found alternative")
    assert_eq(alt.parts, nil, "no parts when nothing is craftable")
end

function tests.alternatives_no_parts_when_craft_costs_more(_, assert_eq)
    -- Buying Bronze Bar at 40c beats crafting it (110c for 2 = 55c each).
    local alts = CheapestWay.Alternatives(partsPick(), testSkillsWithParts(),
        function(id)
            if id == 2841 then return { unit = 40 } end
            return partsPriceFn(id)
        end, partsSaleFn)
    local alt = alts[100]
    assert_eq(alt ~= nil, true, "found alternative")
    assert_eq(alt.parts, nil, "no parts when buying is cheaper")
end

-- PlanTips.CheaperWay renders the make-or-buy lines. PlanTips is pure, so
-- it loads with an empty namespace.

local planTipsNs = {}
local planTipsChunk = loadfile("MehloSkills/PlanTips.lua")
assert(planTipsChunk, "cannot load MehloSkills/PlanTips.lua")
planTipsChunk("MehloSkills", planTipsNs)
local PlanTips = planTipsNs.PlanTips
assert(type(PlanTips) == "table", "PlanTips.lua did not define ns.PlanTips")

function tests.cheaper_way_appends_part_lines(_, assert_eq)
    local tip = PlanTips.CheaperWay({
        recipe = "Rough Bronze Leggings", saveCopper = 3000, savePct = 0.30, spend = 7000,
        parts = { { itemId = 2841, name = "Bronze Bar", buyCost = 230, craftCost = 55, makes = 2 } },
    })
    assert_eq(tip ~= nil, true, "expected a tip")
    local found = false
    for _, line in ipairs(tip.lines) do
        if line == "Bronze Bar: buy 230c, make 55c per unit (saves 175c)" then
            found = true
        end
    end
    assert_eq(found, true, "make-or-buy line with per-unit note")
end

function tests.cheaper_way_part_line_single_make(_, assert_eq)
    local tip = PlanTips.CheaperWay({
        recipe = "X", saveCopper = 3000, savePct = 0.30, spend = 7000,
        parts = { { itemId = 2841, name = "Bronze Bar", buyCost = 230, craftCost = 55, makes = 1 } },
    })
    local found = false
    for _, line in ipairs(tip.lines) do
        if line == "Bronze Bar: buy 230c, make 55c (saves 175c)" then
            found = true
        end
    end
    assert_eq(found, true, "no per-unit note when the craft makes one")
end

function tests.cheaper_way_no_part_lines_without_parts(_, assert_eq)
    local tip = PlanTips.CheaperWay({
        recipe = "X", saveCopper = 3000, savePct = 0.30, spend = 7000,
        parts = {},
    })
    for _, line in ipairs(tip.lines) do
        assert_eq(string.find(line, "saves", 1, true) ~= nil, false,
            "no make-or-buy line without parts")
    end
end

function tests.cheaper_way_foot_says_held_counts_as_free(_, assert_eq)
    local tip = PlanTips.CheaperWay({
        recipe = "X", saveCopper = 3000, savePct = 0.30, spend = 7000,
        parts = {},
    })
    assert_eq(tip.foot,
        "What you hold counts as free. The game does not say when it turns yellow.",
        "the foot says held materials are free")
end

function tests.alternatives_skips_unpriced_candidate(_, assert_eq)
    local skills = testSkills()
    local recipes = skills.characters.G1.professions.Blacksmithing.recipes
    table.insert(recipes, 1, {
        recipeID = 20, name = "Unpriced Thing", learned = true, diff = 0,
        out = 3010, makes = 1, r = { { id = 9999, qty = 1 } },
    })
    local pick = {
        guid = "G1", profession = "Blacksmithing",
        steps = {{
            from = 100, to = 110, recipe = "Heavy Grinding Stone", out = 2000, makes = 1,
            needs = {{ item = 2835, need = 50 }}
        }}
    }
    local priceFn = function(id)
        if id == 2835 then return { unit = 10 } end
        if id == 2841 then return { unit = 5 } end
        if id == 2840 then return { unit = 3 } end
        return nil
    end
    local saleFn = function(id)
        if id == 2000 then return 50 end
        if id == 3000 then return 40 end
        return nil
    end
    local alts = CheapestWay.Alternatives(pick, skills, priceFn, saleFn)
    assert_eq(alts[100] ~= nil, true, "a later priced candidate is still found")
    assert_eq(alts[100].recipe, "Rough Bronze Leggings")
    assert_eq(alts[100].show, true)
end

function tests.alternatives_prefers_a_shown_candidate(_, assert_eq)
    local skills = testSkills()
    local recipes = skills.characters.G1.professions.Blacksmithing.recipes
    recipes[#recipes + 1] = {
        recipeID = 21, name = "Cheap But No Return", learned = true, diff = 0,
        out = 3011, makes = 1, r = { { id = 2840, qty = 1 } },
    }
    local pick = {
        guid = "G1", profession = "Blacksmithing",
        steps = {{
            from = 100, to = 110, recipe = "Heavy Grinding Stone", out = 2000, makes = 1,
            needs = {{ item = 2835, need = 50 }}
        }}
    }
    local priceFn = function(id)
        if id == 2835 then return { unit = 10 } end
        if id == 2841 then return { unit = 5 } end
        if id == 2840 then return { unit = 3 } end
        return nil
    end
    local saleFn = function(id)
        if id == 2000 then return 50 end
        if id == 3000 then return 40 end
        return nil
    end
    local alts = CheapestWay.Alternatives(pick, skills, priceFn, saleFn)
    assert_eq(alts[100] ~= nil, true)
    assert_eq(alts[100].recipe, "Rough Bronze Leggings",
        "a candidate that shows beats a bigger saving that is hidden")
    assert_eq(alts[100].show, true)
end

function tests.alternatives_unpriced_step_does_not_hide_later_steps(_, assert_eq)
    local pick = {
        guid = "G1", profession = "Blacksmithing", steps = {
            { from = 100, to = 110, recipe = "Unpriced Step", out = 2001, makes = 1,
              needs = {{ item = 7777, need = 5 }} },
            { from = 110, to = 120, recipe = "Heavy Grinding Stone", out = 2000, makes = 1,
              needs = {{ item = 2835, need = 50 }} } }
    }
    local priceFn = function(id)
        if id == 2835 then return { unit = 10 } end
        if id == 2841 then return { unit = 5 } end
        if id == 2840 then return { unit = 3 } end
        return nil
    end
    local saleFn = function(id)
        if id == 2000 then return 50 end
        if id == 3000 then return 40 end
        return nil
    end
    local alts = CheapestWay.Alternatives(pick, testSkills(), priceFn, saleFn)
    assert_eq(alts[100], nil, "the unpriced step gets no advice")
    assert_eq(alts[110] ~= nil, true, "a later priced step is still advised")
    assert_eq(alts[110].recipe, "Rough Bronze Leggings")
    assert_eq(alts[110].show, true)
end

function tests.compare_nil_when_alt_spend_unknown(_, assert_eq)
    assert_eq(CheapestWay.Compare({ spend = 10000 }, {}), nil, "an unknown alternative spend is not free")
end

function tests.compare_reports_net_after_back_loss(_, assert_eq)
    local r = CheapestWay.Compare({ spend = 10000, back = 5000 }, { spend = 8000, back = 4500 })
    assert_eq(r ~= nil, true, "expected a result")
    assert_eq(r.show, true, "show")
    assert_eq(r.net, 1500, "net")
end

function tests.alternatives_prefers_the_bigger_net(_, assert_eq)
    local skills = testSkills()
    local recipes = skills.characters.G1.professions.Blacksmithing.recipes
    recipes[#recipes + 1] = {
        recipeID = 22, name = "Big Save Big Loss", learned = true, diff = 0,
        out = 3012, makes = 1, r = { { id = 2840, qty = 1 } },
    }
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
        if id == 3012 then return 5 end    -- Big Save Big Loss sale 5c
        return nil
    end
    -- Route: 50 Rough Stone * 10c = 500c spend, sells back 500c.
    -- Rough Bronze Leggings: spend 310c, back 400c, save 190c, net 90c, shows.
    -- Big Save Big Loss: spend 30c, back 50c, save 470c, back loss 450c, net 20c, shows.
    -- The smaller saving (Bronze Leggings) has the bigger net and should win.
    local alts = CheapestWay.Alternatives(pick, skills, priceFn, saleFn)
    assert_eq(alts[100].recipe, "Rough Bronze Leggings", "the bigger net wins over the bigger save")
    assert_eq(alts[100].show, true)
end

-- SpendOnStock: pure make-or-buy for a whole craft span, drawing down held
-- stock, buying the rest, and possibly crafting missing reagents in-house.
-- All prices are plain copper integers.

local function smeltBronzeRecipes()
    return {
        { name = "Smelt Bronze", learned = true, out = 2841, makes = 2,
          r = { { id = 2840, qty = 2 }, { id = 3576, qty = 1 } } },
    }
end

local function makePriceFn(prices)
    return function(id)
        local p = prices[id]
        if p == nil then return nil end
        return { unit = p }
    end
end

function tests.spend_on_stock_makes_parts_from_held_raw(_, assert_eq)
    local stock = { [2841] = 15, [2840] = 81 }
    local prices = { [2841] = 230, [2840] = 156, [3576] = 256 }
    local result = CheapestWay.SpendOnStock(
        stock, { { id = 2841, n = 6 } }, 8,
        makePriceFn(prices), smeltBronzeRecipes(), "cheapest")
    assert_eq(result ~= nil, true, "expected a priced result")
    assert_eq(result.spend, 4352, "spend")
    assert_eq(result.stock[2841], 1, "leftover Bronze Bars")
    assert_eq(result.stock[2840], 47, "leftover Copper Bars")
    assert_eq(stock[2841], 15, "caller's Bronze Bars untouched")
    assert_eq(stock[2840], 81, "caller's Copper Bars untouched")
end

function tests.spend_on_stock_prefer_make_vs_cheapest(_, assert_eq)
    local stock = { [2841] = 15, [2840] = 81 }
    local prices = { [2841] = 100, [2840] = 156, [3576] = 256 }
    local reagents = { { id = 2841, n = 6 } }
    local recipes = smeltBronzeRecipes()

    local cheapest = CheapestWay.SpendOnStock(
        stock, reagents, 8, makePriceFn(prices), recipes, "cheapest")
    assert_eq(cheapest ~= nil, true, "cheapest: expected a result")
    assert_eq(cheapest.spend, 3300, "cheapest: buying at 100c each beats crafting")

    local preferMake = CheapestWay.SpendOnStock(
        stock, reagents, 8, makePriceFn(prices), recipes, "prefer-make")
    assert_eq(preferMake ~= nil, true, "prefer-make: expected a result")
    assert_eq(preferMake.spend, 4352, "prefer-make: crafts even when buying would be cheaper")
end

function tests.spend_on_stock_nil_when_unpriced(_, assert_eq)
    local r1 = CheapestWay.SpendOnStock(
        {}, { { id = 9999, n = 1 } }, 1,
        makePriceFn({}), {}, "cheapest")
    assert_eq(r1, nil, "no price and no recipe means nil")

    local prices = { [2840] = 156 }
    local r2 = CheapestWay.SpendOnStock(
        {}, { { id = 2841, n = 6 } }, 8,
        makePriceFn(prices), smeltBronzeRecipes(), "cheapest")
    assert_eq(r2, nil, "unpriced craft reagent means nil")
end

function tests.spend_on_stock_makes_when_item_has_no_price(_, assert_eq)
    local stock = {}
    local prices = { [2840] = 156, [3576] = 256 }
    local reagents = { { id = 2841, n = 2 } }
    local recipes = smeltBronzeRecipes()

    local cheapest = CheapestWay.SpendOnStock(
        stock, reagents, 1, makePriceFn(prices), recipes, "cheapest")
    assert_eq(cheapest ~= nil, true, "cheapest: expected a result")
    assert_eq(cheapest.spend, 568, "cheapest: one smelt costs 2*156 + 256")

    local preferMake = CheapestWay.SpendOnStock(
        stock, reagents, 1, makePriceFn(prices), recipes, "prefer-make")
    assert_eq(preferMake ~= nil, true, "prefer-make: expected a result")
    assert_eq(preferMake.spend, 568, "prefer-make: one smelt costs 2*156 + 256")
end

function tests.spend_on_stock_tie_buys_and_keeps_stock_untouched(_, assert_eq)
    -- One bar costs 568 to buy and 568 to make (2*156 + 256), so cheapest
    -- mode buys. A bought bar must not leave a crafted leftover bar behind.
    local stock = {}
    local prices = { [2841] = 568, [2840] = 156, [3576] = 256 }
    local result = CheapestWay.SpendOnStock(
        stock, { { id = 2841, n = 1 } }, 1,
        makePriceFn(prices), smeltBronzeRecipes(), "cheapest")
    assert_eq(result ~= nil, true, "expected a priced result")
    assert_eq(result.spend, 568, "the tie costs 568 either way")
    assert_eq(result.stock[2841] or 0, 0, "buying leaves no leftover bar")
end

-- Held-aware Alternatives: fifth argument `held` carries stock through
-- route steps and prices each candidate on the stock as it stands.

local function heldAltSkills()
    return { characters = { G1 = { professions = {
        Blacksmithing = { skill = 103, max = 300, recipes = {
            { name = "Rough Bronze Leggings", learned = true, diff = 0, out = 2865, makes = 1,
              r = { { id = 2841, qty = 6 } } },
            { name = "Patterned Bronze Bracers", learned = true, diff = 0, out = 2868, makes = 1,
              r = { { id = 2841, qty = 5 }, { id = 3478, qty = 2 } } },
            { name = "Coarse Grinding Stone", learned = true, diff = 3, out = 3478, makes = 1,
              r = { { id = 2836, qty = 2 } } } },
        },
        Mining = { skill = 100, max = 300, recipes = {
            { name = "Smelt Bronze", learned = true, diff = 0, out = 2841, makes = 2,
              r = { { id = 2840, qty = 2 }, { id = 3576, qty = 1 } } } } } } } } }
end

local function heldAltPriceFn(id)
    local prices = {
        [2838] = 370, [2841] = 230, [3478] = 335,
        [2840] = 156, [3576] = 256, [2836] = 112,
    }
    local p = prices[id]
    if p == nil then return nil end
    return { unit = p }
end

local function heldAltSaleFn(id)
    if id == 2868 then return 800 end
    if id == 2865 then return 700 end
    return nil
end

function tests.alternatives_blacksmithing_115_saves_1440_with_held_stock(_, assert_eq)
    local skills = heldAltSkills()
    local pick = { guid = "G1", profession = "Blacksmithing", steps = {
        { from = 103, to = 115, recipe = "Heavy Grinding Stone", out = 3486, makes = 1,
          needs = { { item = 2838, need = 36 } } },
        { from = 115, to = 123, recipe = "Patterned Bronze Bracers", out = 2868, makes = 1,
          needs = { { item = 2841, need = 40 }, { item = 3478, need = 16 } } } } }
    local held = { [2841] = 15, [2836] = 6, [3478] = 2, [2840] = 81 }
    local alts = CheapestWay.Alternatives(pick, skills, heldAltPriceFn, heldAltSaleFn, held)
    assert_eq(type(alts), "table", "returns a table")
    local alt = alts[115]
    assert_eq(alt ~= nil, true, "found alternative for step 115")
    assert_eq(alt.recipe, "Rough Bronze Leggings", "recipe name")
    assert_eq(alt.spend, 4352, "spend")
    assert_eq(alt.saveCopper, 1440, "saveCopper")
    assert_eq(alt.show, true, "show")
end

local function heldCarrySkills()
    return { characters = { G1 = { professions = {
        Blacksmithing = { skill = 100, max = 200, recipes = {
            { name = "Alt", learned = true, diff = 0, out = 3000, makes = 1,
              r = { { id = 2841, qty = 1 } } } } } } } } }
end

local function heldCarryPick()
    return { guid = "G1", profession = "Blacksmithing", steps = {
        { from = 100, to = 110, recipe = "R1", out = 2000, makes = 1,
          needs = { { item = 2841, need = 4 } } },
        { from = 110, to = 120, recipe = "R2", out = 2001, makes = 1,
          needs = { { item = 2835, need = 100 } } } } }
end

local function heldCarryPriceFn(id)
    if id == 2841 then return { unit = 100 } end
    if id == 2835 then return { unit = 20 } end
    return nil
end

local function heldCarrySaleFn()
    return 1
end

function tests.alternatives_carry_stock_through_route_steps(_, assert_eq)
    local skills = heldCarrySkills()
    local pick = heldCarryPick()
    local held = { [2841] = 10 }
    local alts = CheapestWay.Alternatives(pick, skills, heldCarryPriceFn, heldCarrySaleFn, held)
    assert_eq(type(alts), "table", "returns a table")
    local alt = alts[110]
    assert_eq(alt ~= nil, true, "found alternative for step 110")
    assert_eq(alt.spend, 400, "spend after carrying stock: 6 bars still held after step 1")
    assert_eq(alt.saveCopper, 1600, "saveCopper: route spends 2000, alt spends 400")
end

function tests.alternatives_without_held_prices_at_market(_, assert_eq)
    local skills = heldCarrySkills()
    local pick = heldCarryPick()
    local alts = CheapestWay.Alternatives(pick, skills, heldCarryPriceFn, heldCarrySaleFn)
    assert_eq(type(alts), "table", "returns a table")
    local alt = alts[110]
    assert_eq(alt ~= nil, true, "found alternative for step 110")
    assert_eq(alt.spend, 1000, "spend")
    assert_eq(alt.saveCopper, 1000, "saveCopper")
end

-- PartCost: picks the cheapest learned recipe when multiple exist.

local function cheapSmeltRecipes()
    return {
        { name = "Dear Smelt", learned = true, out = 2841, makes = 1,
          r = { { id = 2840, qty = 4 } } },
        { name = "Cheap Smelt", learned = true, out = 2841, makes = 1,
          r = { { id = 2840, qty = 1 } } },
    }
end

local function cheapSmeltPrices(id)
    if id == 2841 then return { unit = 1000 } end
    if id == 2840 then return { unit = 10 } end
    return nil
end

function tests.part_cost_picks_cheapest_learned_recipe(_, assert_eq)
    local result = CheapestWay.PartCost(2841, cheapSmeltRecipes(), cheapSmeltPrices)
    assert_eq(result ~= nil, true, "expected a result")
    assert_eq(result.craftName, "Cheap Smelt", "craftName is the cheapest recipe")
    assert_eq(result.craftCost, 10, "craftCost uses the cheapest recipe's reagents")
end

-- Alternatives: a malformed step does not end the route loop.

local function badStepSkills()
    return { characters = { G1 = { professions = {
        Blacksmithing = { skill = 100, max = 200, recipes = {
            { name = "Alt", learned = true, diff = 0, out = 3000, makes = 1,
              r = { { id = 2841, qty = 1 } } } } } } } } }
end

local function badStepPriceFn(id)
    if id == 2841 then return { unit = 100 } end
    if id == 2835 then return { unit = 20 } end
    return nil
end

local function badStepSaleFn()
    return 1
end

function tests.alternatives_malformed_step_does_not_end_the_loop(_, assert_eq)
    local pick = { guid = "G1", profession = "Blacksmithing", steps = {
        { from = "x", to = 110, recipe = "Bad", needs = {} },
        { from = 110, to = 120, recipe = "R2", out = 2001, makes = 1,
          needs = { { item = 2835, need = 100 } } } } }
    local alts = CheapestWay.Alternatives(pick, badStepSkills(), badStepPriceFn, badStepSaleFn)
    assert_eq(alts[110] ~= nil, true, "step after the malformed one still gets an alternative")
    assert_eq(alts[110].spend, 1000, "spend for the later step is correct")
end

-- Alternatives: units a route step makes are stock for the later steps.

local BOLT, CLOTH, THREAD, LEATHER = 2997, 2592, 2321, 2319

local function woolSkills(candidate)
    return { characters = { G1 = { professions = {
        Tailoring = { skill = 70, max = 150, recipes = {
            { name = "Bolt of Woolen Cloth", learned = true, diff = 1, out = BOLT, makes = 1,
              r = { { id = CLOTH, qty = 3 } } },
            candidate or { name = "Simple Kilt", learned = true, diff = 0, out = 10047, makes = 1,
              r = { { id = THREAD, qty = 1 } } } } } } } } }
end

local function woolPrice(id)
    local prices = { [CLOTH] = 170, [THREAD] = 108, [LEATHER] = 1000, [BOLT] = 900 }
    local p = prices[id]
    if p == nil then return nil end
    return { unit = p }
end

local function woolNoSale()
    return nil
end

local function boltStep()
    return { from = 70, to = 80, recipe = "Bolt of Woolen Cloth", out = BOLT, makes = 1,
        needs = { { item = CLOTH, need = 30 } } }
end

local function capeStep(from, bolts)
    return { from = from, to = from + 10, recipe = "Woolen Cape", out = 2584, makes = 1,
        needs = { { item = BOLT, need = bolts }, { item = THREAD, need = bolts } } }
end

local function woolPick(...)
    return { guid = "G1", profession = "Tailoring", steps = { ... } }
end

function tests.alternatives_made_units_are_not_paid_twice(_, assert_eq)
    local alts = CheapestWay.Alternatives(woolPick(boltStep(), capeStep(80, 10)),
        woolSkills(), woolPrice, woolNoSale)
    assert_eq(alts[80].saveCopper, 0, "cape step needs only thread")
    assert_eq(alts[80].show, false, "no saving to show")
end

function tests.alternatives_replaced_producer_is_charged(_, assert_eq)
    local alts = CheapestWay.Alternatives(woolPick(boltStep(), capeStep(80, 10)),
        woolSkills(), woolPrice, woolNoSale)
    assert_eq(alts[70].spend, 6180, "kilt thread plus ten bolts made again")
    assert_eq(alts[70].saveCopper, -1080, "costs more than the route")
    assert_eq(alts[70].show, false, "not shown")
end

function tests.alternatives_used_units_are_not_also_sold(_, assert_eq)
    local alts = CheapestWay.Alternatives(woolPick(boltStep(), capeStep(80, 4)),
        woolSkills(), woolPrice, function(id)
            if id == BOLT then return 1000 end
            if id == 10047 then return 500 end
            return nil
        end)
    assert_eq(alts[70].spend, 3120, "kilt thread plus four bolts made again")
    assert_eq(alts[70].net, 980, "only the six unused bolts count as sold")
    assert_eq(alts[70].show, true, "true saving shows")
end

function tests.alternatives_held_units_stay_free_beside_made_ones(_, assert_eq)
    local alts = CheapestWay.Alternatives(woolPick(boltStep(), capeStep(80, 10)),
        woolSkills(), woolPrice, woolNoSale, { [BOLT] = 5 })
    assert_eq(alts[70].spend, 3630, "five held bolts are free, five are made again")
    assert_eq(alts[80].spend, 1080, "cape step alternative")
end

function tests.alternatives_single_step_is_unchanged(_, assert_eq)
    local alts = CheapestWay.Alternatives(woolPick(capeStep(80, 10)),
        woolSkills(), woolPrice, woolNoSale)
    assert_eq(alts[80].spend, 1080, "spend")
    assert_eq(alts[80].saveCopper, 5100, "no earlier step made the bolts")
end

function tests.alternatives_unpriced_later_step_still_needs_made_units(_, assert_eq)
    local cape = capeStep(80, 10)
    cape.needs[2] = { item = 9999, need = 1 }
    local alts = CheapestWay.Alternatives(woolPick(boltStep(), cape),
        woolSkills(), woolPrice, woolNoSale)
    assert_eq(alts[80], nil, "unpriced route step has no alternative")
    assert_eq(alts[70].spend, 6180, "the ten bolts are still charged")
end

function tests.alternatives_cannot_take_units_a_later_step_needs(_, assert_eq)
    local vest = { name = "Bolt Vest", learned = true, diff = 0, out = 12345, makes = 1,
        r = { { id = BOLT, qty = 1 } } }
    local leather = { from = 80, to = 90, recipe = "Leather Thing", out = 5000, makes = 1,
        needs = { { item = LEATHER, need = 10 } } }
    local alts = CheapestWay.Alternatives(woolPick(boltStep(), leather, capeStep(90, 10)),
        woolSkills(vest), woolPrice, woolNoSale)
    assert_eq(alts[80].spend, 5100, "bolts taken early are made again for the cape")
    assert_eq(alts[80].saveCopper, 4900, "saveCopper")
end

function tests.alternatives_unpriced_step_listing_an_item_twice(_, assert_eq)
    local cape = capeStep(80, 6)
    cape.needs = { { item = BOLT, need = 6 }, { item = BOLT, need = 6 }, { item = 9999, need = 1 } }
    local alts = CheapestWay.Alternatives(woolPick(boltStep(), cape),
        woolSkills(), woolPrice, woolNoSale)
    assert_eq(alts[70].spend, 6180, "the ten made bolts are charged once each")
end

-- Alternatives: held materials a later step needs are not free twice.

local function vest(item)
    return { name = "Cloth Vest", learned = true, diff = 0, out = 12345, makes = 1,
        r = { { id = item, qty = 1 } } }
end

local function needStep(from, out, ...)
    return { from = from, to = from + 10, recipe = "Step " .. from, out = out, makes = 1,
        needs = { ... } }
end

local function heldPick(item, second)
    return woolPick(needStep(80, 5000, { item = LEATHER, need = 10 }),
        second or needStep(90, 5001, { item = item, need = 10 }))
end

function tests.alternatives_held_units_a_later_step_needs_are_charged(_, assert_eq)
    local alts = CheapestWay.Alternatives(heldPick(CLOTH), woolSkills(vest(CLOTH)),
        woolPrice, woolNoSale, { [CLOTH] = 10 })
    assert_eq(alts[80].spend, 1700, "the later step buys the ten cloth")
    assert_eq(alts[80].saveCopper, 8300, "saveCopper")
end

function tests.alternatives_enough_held_for_both_is_not_charged(_, assert_eq)
    local alts = CheapestWay.Alternatives(heldPick(CLOTH), woolSkills(vest(CLOTH)),
        woolPrice, woolNoSale, { [CLOTH] = 20 })
    assert_eq(alts[80].spend, 0, "both are covered by held cloth")
    assert_eq(alts[80].saveCopper, 10000, "saveCopper")
end

function tests.alternatives_unpriced_later_step_still_uses_held_units(_, assert_eq)
    local second = needStep(90, 5001, { item = CLOTH, need = 10 }, { item = 9999, need = 1 })
    local alts = CheapestWay.Alternatives(heldPick(CLOTH, second), woolSkills(vest(CLOTH)),
        woolPrice, woolNoSale, { [CLOTH] = 10 })
    assert_eq(alts[80].spend, 1700, "the unpriced step needs the held cloth too")
end

function tests.alternatives_unpriced_later_step_keeps_an_untouched_alternative(_, assert_eq)
    local second = needStep(90, 5001, { item = CLOTH, need = 10 }, { item = 9999, need = 1 })
    local alts = CheapestWay.Alternatives(heldPick(CLOTH, second), woolSkills(vest(CLOTH)),
        woolPrice, woolNoSale, { [CLOTH] = 20 })
    assert_eq(alts[80].spend, 0, "enough cloth for both")
end

function tests.alternatives_held_units_without_a_price_drop_the_alternative(_, assert_eq)
    local alts = CheapestWay.Alternatives(heldPick(8888), woolSkills(vest(8888)),
        woolPrice, woolNoSale, { [8888] = 10 })
    assert_eq(alts[80], nil, "the replacement cost is unknown")
end

function tests.alternatives_held_units_used_by_an_unpriced_step_are_gone(_, assert_eq)
    local first = needStep(80, 5000, { item = CLOTH, need = 10 }, { item = 9999, need = 1 })
    local alts = CheapestWay.Alternatives(
        woolPick(first, needStep(90, 5001, { item = CLOTH, need = 10 })),
        woolSkills(vest(CLOTH)), woolPrice, woolNoSale, { [CLOTH] = 10 })
    assert_eq(alts[90].saveCopper, 0, "the later step has to buy its cloth")
end

function tests.alternatives_no_credit_for_held_units_left_over(_, assert_eq)
    local first = needStep(80, 5000, { item = CLOTH, need = 10 }, { item = LEATHER, need = 1 })
    local alts = CheapestWay.Alternatives(
        woolPick(first, needStep(90, 5001, { item = CLOTH, need = 10 })),
        woolSkills(), woolPrice, woolNoSale, { [CLOTH] = 10 })
    assert_eq(alts[80].spend, 1080, "thread only, nothing taken off for the unused cloth")
end

return tests
