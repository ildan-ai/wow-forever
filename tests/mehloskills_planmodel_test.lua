local ns = ...

local fixture = loadfile("tests/mehloskills_plan_fixture.lua")
assert(fixture, "cannot load plan fixture")
local F = fixture()

_ = ns

local tests = {}

-- Load the modules under test into a fresh namespace, in dependency
-- order, the way the game loads them into one shared table.
local FILES = {
    "MehloSkills/Stock.lua",
    "MehloSkills/Plan.lua",
    "MehloSkills/ProfFormat.lua",
    "MehloSkills/PlanPicks.lua",
    "MehloSkills/PlanModel.lua",
}

local function loadAll(skipPlan)
    local ns2 = {}
    for _, file in ipairs(FILES) do
        if not (skipPlan and file == "MehloSkills/Plan.lua") then
            local chunk = loadfile(file)
            assert(chunk, "cannot load " .. file)
            chunk("MehloSkills", ns2)
        end
    end
    return ns2
end

-- Shared world: one warrior with Mining at 10 of 75, plus the single
-- route step and its reagent the tests plan around.
local STEP_MINING = F.step("Mining", "Smelt Copper", 2841, 10, 40, { { id = 2770, n = 1 } })

local function world()
    local db = {}
    local record = F.char(db, "G1", "Mehl", "Oc")
    record.class = "WARRIOR"
    record.level = 20
    F.prof(db, "G1", "Mining", 10, 75, nil)
    return db
end

tests.context_collects_env_fields = function(_, assert_eq)
    local ns2 = loadAll(false)
    local db = world()
    local steps = F.stepsFn({ STEP_MINING })

    _G.MehloMarket_LevelingStepsFor = steps
    local savedPrice = _G.MehloMarket_BuyPriceFor
    _G.MehloMarket_BuyPriceFor = nil
    local ctx = ns2.PlanModel.Context({ skills = db, bags = nil, settings = { planLevels = 10 } })
    assert_eq(ctx.steps, steps, "steps global picked up")
    assert_eq(ctx.levels, 10, "saved level count used")
    assert_eq(ctx.stock, nil, "no bags db means no stock")
    assert_eq(ctx.price, nil, "no price global means no price")
    _G.MehloMarket_BuyPriceFor = function() return nil end
    local ctx2price = ns2.PlanModel.Context({ skills = db, settings = {} })
    assert_eq(type(ctx2price.price), "function", "price global picked up")
    _G.MehloMarket_BuyPriceFor = nil
    _G.MehloMarket_LevelingStepsFor = nil
    _G.MehloMarket_BuyPriceFor = savedPrice

    local ctx2 = ns2.PlanModel.Context({ skills = db, settings = {} })
    assert_eq(ctx2.steps, nil, "missing steps global gives nil steps")

    local ctx3 = ns2.PlanModel.Context(nil)
    assert_eq(ctx3.levels, 20, "nil env falls back to default levels")

    local bags = F.bagsDB()
    F.hold(bags, "G1", "bags", 2770, 1)
    local ctx4 = ns2.PlanModel.Context({ skills = db, bags = bags, settings = {} })
    assert_eq(type(ctx4.stock), "table", "bags db gives a stock index")
end

tests.banks_asks_stock_per_guid = function(_, assert_eq)
    local ns2 = loadAll(false)
    local db = world()
    local bags = F.bagsDB()
    F.hold(bags, "G1", "bank", 2770, 3)
    F.hold(bags, "G2", "bags", 2770, 1)
    local ctx = ns2.PlanModel.Context({ skills = db, bags = bags, settings = {} })

    local banks = ns2.PlanModel.Banks(ctx)
    assert_eq(banks.G1, true, "scanned bank reads true")
    -- Strict false, so a missing bank scan can never read as true.
    assert_eq(banks.G2, false, "unscanned bank reads false")

    assert_eq(ns2.PlanModel.Banks({}), nil, "no stock means no answer")
end

tests.build_first_use_default = function(_, assert_eq)
    local ns2 = loadAll(false)
    local db = world()
    _G.MehloMarket_LevelingStepsFor = F.stepsFn({ STEP_MINING })

    local ctx = ns2.PlanModel.Context({ skills = db, settings = {}, loggedGuid = "G1" })
    local model = ns2.PlanModel.Build(ctx)
    assert_eq(#model.picks, 1, "first use picks the saved profession")
    assert_eq(model.picks[1].guid, "G1", "first use pick guid")
    assert_eq(model.picks[1].profession, "Mining", "first use pick profession")
    assert_eq(model.failed, false, "plan builds")
    assert_eq(model.result.picks[1].ok, true, "pick plans cleanly")
    assert_eq(model.result.picks[1].from, 10, "plan starts at the saved skill")
    assert_eq(model.result.picks[1].target, 30, "default levels span twenty")
    assert_eq(model.levels, 20, "model carries the level count")

    local ctx5 = ns2.PlanModel.Context({ skills = db, settings = { planLevels = 5 }, loggedGuid = "G1" })
    local model5 = ns2.PlanModel.Build(ctx5)
    assert_eq(model5.result.picks[1].target, 15, "five levels span five")
    -- No stock and no price: the missing ore is reported as unpriced.
    assert_eq(#model5.result.unpriced, 1, "one unpriced item")
    assert_eq(model5.result.unpriced[1].item, 2770, "unpriced item id")
    assert_eq(model5.result.unpriced[1].count, 5, "unpriced count")
    _G.MehloMarket_LevelingStepsFor = nil
end

tests.build_nothing_checked = function(_, assert_eq)
    local ns2 = loadAll(false)
    local db = world()
    _G.MehloMarket_LevelingStepsFor = F.stepsFn({ STEP_MINING })

    local ctx = ns2.PlanModel.Context({ skills = db, settings = { planPicks = {} }, loggedGuid = "G1" })
    local model = ns2.PlanModel.Build(ctx)
    assert_eq(#model.picks, 0, "saved empty list gives no picks")
    assert_eq(#model.result.picks, 0, "planner sees no picks")
    assert_eq(model.failed, false, "empty plan still builds")
    _G.MehloMarket_LevelingStepsFor = nil
end

tests.build_never_throws = function(_, assert_eq)
    local ns2 = loadAll(false)

    local model = ns2.PlanModel.Build(nil)
    assert_eq(type(model), "table", "nil ctx still returns a model")
    assert_eq(type(model.picks), "table", "nil ctx picks is a table")
    assert_eq(model.failed == false or model.failed == true, true, "nil ctx failed is a boolean")

    local model2 = ns2.PlanModel.Build({ skills = "junk", settings = 7 })
    assert_eq(type(model2), "table", "junk ctx still returns a model")
    assert_eq(type(model2.picks), "table", "junk ctx picks is a table")
    assert_eq(model2.failed == false or model2.failed == true, true, "junk ctx failed is a boolean")
end

tests.build_without_planner_fails = function(_, assert_eq)
    -- Plan.lua is left out on purpose, so ns.Plan is missing entirely.
    local ns2 = loadAll(true)
    local db = world()
    _G.MehloMarket_LevelingStepsFor = F.stepsFn({ STEP_MINING })

    local ctx = ns2.PlanModel.Context({ skills = db, settings = {}, loggedGuid = "G1" })
    local model = ns2.PlanModel.Build(ctx)
    assert_eq(model.failed, true, "missing planner fails")
    assert_eq(model.result, nil, "missing planner gives no result")
    _G.MehloMarket_LevelingStepsFor = nil
end

tests.range_for_uses_the_planner = function(_, assert_eq)
    local ns2 = loadAll(false)
    local db = world()
    F.prof(db, "G1", "Smithing", 70, 75, nil)
    local ctx = ns2.PlanModel.Context({ skills = db, settings = {} })

    local from, target = ns2.PlanModel.RangeFor(ctx, "G1", "Mining")
    assert_eq(from, 10, "range starts at the skill")
    assert_eq(target, 30, "range ends at skill plus levels")

    local from2, target2 = ns2.PlanModel.RangeFor(ctx, "G1", "Smithing")
    assert_eq(from2, 70, "second range starts high")
    assert_eq(target2, 75, "second range caps at the max")

    assert_eq(ns2.PlanModel.RangeFor(ctx, "GZ", "Mining"), nil, "unknown guid gives nil")
    assert_eq(ns2.PlanModel.RangeFor(ctx, "G1", "Cooking"), nil, "unknown profession gives nil")
end

tests.item_name_falls_back = function(_, assert_eq)
    local ns2 = loadAll(false)

    local ctx = ns2.PlanModel.Context({ itemName = function() return "Tin Bar" end })
    assert_eq(ns2.PlanModel.ItemName(ctx, 2840), "Tin Bar", "real name wins")

    local ctxNil = ns2.PlanModel.Context({ itemName = function() return nil end })
    assert_eq(ns2.PlanModel.ItemName(ctxNil, 2840), "item 2840", "nil name falls back")

    local ctxErr = ns2.PlanModel.Context({ itemName = function() error("boom") end })
    assert_eq(ns2.PlanModel.ItemName(ctxErr, 2840), "item 2840", "erroring source falls back")

    local ctxNone = ns2.PlanModel.Context({})
    assert_eq(ns2.PlanModel.ItemName(ctxNone, 2840), "item 2840", "missing source falls back")

    local ctxEmpty = ns2.PlanModel.Context({ itemName = function() return "" end })
    assert_eq(ns2.PlanModel.ItemName(ctxEmpty, 2840), "item 2840", "empty name falls back")
end

tests.who_paints_the_name = function(_, assert_eq)
    local ns2 = loadAll(false)
    local db = world()
    local ctx = ns2.PlanModel.Context({ skills = db, settings = {} })

    assert_eq(ns2.PlanModel.Who(ctx, "G1"), "|cffc79c6eMehl Oc|r", "class color applied")
    assert_eq(ns2.PlanModel.Who(ctx, "G1", " (you)"), "|cffc79c6eMehl Oc (you)|r", "suffix kept inside the color")
    assert_eq(ns2.PlanModel.Who(ctx, "GZ"), "|cffffffffUnknown|r", "unknown guid paints white")
end

tests.age_formats_the_span = function(_, assert_eq)
    local ns2 = loadAll(false)
    local ctx = ns2.PlanModel.Context({ now = 200000 })

    assert_eq(ns2.PlanModel.Age(ctx, 200000 - 86400 * 2), "2d ago", "two days reads as days")
    assert_eq(ns2.PlanModel.Age(ctx, nil), nil, "missing stamp gives nil")
end

tests.place_words = function(_, assert_eq)
    local ns2 = loadAll(false)
    assert_eq(ns2.PlanModel.PlaceWord("bags"), "bags", "bags word")
    assert_eq(ns2.PlanModel.PlaceWord("bank"), "bank", "bank word")
    assert_eq(ns2.PlanModel.PlaceWord("mail"), "mail", "mail word")
    assert_eq(ns2.PlanModel.PlaceWord("junk"), "records", "unknown place reads as records")
end

tests.build_keeps_pick_order = function(_, assert_eq)
    local ns2 = loadAll(false)
    local db = {}
    local rec1 = F.char(db, "G1", "Mehl", "Oc")
    rec1.class = "WARRIOR"
    F.prof(db, "G1", "Mining", 10, 75, nil)
    local rec2 = F.char(db, "G2", "Mehl", "Oa")
    rec2.class = "WARRIOR"
    F.prof(db, "G2", "Mining", 10, 75, nil)
    _G.MehloMarket_LevelingStepsFor = F.stepsFn({ STEP_MINING })

    local ctx = ns2.PlanModel.Context({
        skills = db,
        settings = { planPicks = { { guid = "G2", profession = "Mining" }, { guid = "G1", profession = "Mining" } } },
    })
    local model = ns2.PlanModel.Build(ctx)
    assert_eq(model.picks[1].guid, "G2", "saved order kept first")
    assert_eq(model.picks[2].guid, "G1", "saved order kept second")
    assert_eq(model.result.picks[1].name, "Mehl Oa", "first result name follows saved order")
    assert_eq(model.result.picks[2].name, "Mehl Oc", "second result name follows saved order")
    _G.MehloMarket_LevelingStepsFor = nil
end

tests.goal_unchanged_after_skill_rises = function(_, assert_eq)
    local ns2 = loadAll(false)
    local db = world()
    _G.MehloMarket_LevelingStepsFor = F.stepsFn({ STEP_MINING })

    local settings = { planLevels = 20, planPicks = { { guid = "G1", profession = "Mining", goal = 40 } } }
    local ctx = ns2.PlanModel.Context({ skills = db, settings = settings, loggedGuid = "G1" })
    local model = ns2.PlanModel.Build(ctx)
    assert_eq(model.entries[1].pick.target, 40, "goal used as the target")

    F.prof(db, "G1", "Mining", 25, 75, nil)
    local model2 = ns2.PlanModel.Build(ctx)
    assert_eq(model2.entries[1].pick.target, 40, "target still the saved goal")
    assert_eq(model2.entries[1].pick.from, 25, "from follows the skill")
    assert_eq(settings.planPicks[1].goal, 40, "saved goal untouched")
    _G.MehloMarket_LevelingStepsFor = nil
end

tests.reached_pick_is_not_planned = function(_, assert_eq)
    local ns2 = loadAll(false)
    local db = world()
    F.prof(db, "G1", "Mining", 40, 75, nil)
    _G.MehloMarket_LevelingStepsFor = F.stepsFn({ STEP_MINING })

    local settings = { planLevels = 20, planPicks = { { guid = "G1", profession = "Mining", goal = 40 } } }
    local ctx = ns2.PlanModel.Context({ skills = db, settings = settings, loggedGuid = "G1" })
    local model = ns2.PlanModel.Build(ctx)
    assert_eq(model.picks[1].reached, true, "skill at the goal reads as reached")
    assert_eq(model.entries[1].pick.reached, true, "entry carries the reached stub")
    assert_eq(model.entries[1].pick.from, 40, "stub from is the skill")
    assert_eq(model.entries[1].pick.target, 40, "stub target is the goal")
    assert_eq(model.entries[1].index, nil, "reached pick maps to no result row")
    assert_eq(#model.result.picks, 0, "reached pick is not planned")
    assert_eq(model.allReached, true, "one reached pick is all reached")
    assert_eq(#model.result.buy, 0, "nothing to buy")
    _G.MehloMarket_LevelingStepsFor = nil
end

tests.one_reached_one_open = function(_, assert_eq)
    local ns2 = loadAll(false)
    local db = world()
    F.prof(db, "G1", "Mining", 40, 75, nil)
    local rec2 = F.char(db, "G2", "Mehl", "Oa")
    rec2.class = "WARRIOR"
    F.prof(db, "G2", "Mining", 10, 75, nil)
    _G.MehloMarket_LevelingStepsFor = F.stepsFn({ STEP_MINING })

    local settings = { planLevels = 20, planPicks = {
        { guid = "G1", profession = "Mining", goal = 40 },
        { guid = "G2", profession = "Mining", goal = 40 },
    } }
    local ctx = ns2.PlanModel.Context({ skills = db, settings = settings, loggedGuid = "G1" })
    local model = ns2.PlanModel.Build(ctx)
    assert_eq(#model.entries, 2, "one entry per pick in pick order")
    assert_eq(model.entries[1].index, nil, "first pick is reached")
    assert_eq(model.entries[2].index, 1, "open pick maps to the first result row")
    assert_eq(model.allReached, false, "an open pick keeps allReached false")
    _G.MehloMarket_LevelingStepsFor = nil
end

tests.lists_shrink_as_skill_rises = function(_, assert_eq)
    local ns2 = loadAll(false)
    local db = world()
    _G.MehloMarket_LevelingStepsFor = F.stepsFn({ STEP_MINING })

    local settings = { planLevels = 20, planPicks = { { guid = "G1", profession = "Mining", goal = 40 } } }
    local ctx = ns2.PlanModel.Context({ skills = db, settings = settings, loggedGuid = "G1" })
    local model = ns2.PlanModel.Build(ctx)
    local result = model.result
    assert_eq(#result.buy + #result.unpriced + #result.craft > 0, true, "open goal lists work")

    F.prof(db, "G1", "Mining", 40, 75, nil)
    local model2 = ns2.PlanModel.Build(ctx)
    local result2 = model2.result
    assert_eq(#result2.buy + #result2.unpriced + #result2.craft, 0, "reached goal empties the lists")
    _G.MehloMarket_LevelingStepsFor = nil
end

tests.missing_goal_gets_one_once = function(_, assert_eq)
    local ns2 = loadAll(false)
    local db = world()
    _G.MehloMarket_LevelingStepsFor = F.stepsFn({ STEP_MINING })

    local settings = { planLevels = 20, planPicks = { { guid = "G1", profession = "Mining" } } }
    local ctx = ns2.PlanModel.Context({ skills = db, settings = settings, loggedGuid = "G1" })
    ns2.PlanModel.Build(ctx)
    assert_eq(settings.planPicks[1].goal, 30, "missing goal saved as skill plus levels")

    F.prof(db, "G1", "Mining", 25, 75, nil)
    ns2.PlanModel.Build(ctx)
    assert_eq(settings.planPicks[1].goal, 30, "saved goal not moved by a second build")
    _G.MehloMarket_LevelingStepsFor = nil
end

tests.damaged_goal = function(_, assert_eq)
    local ns2 = loadAll(false)
    local db = world()
    _G.MehloMarket_LevelingStepsFor = F.stepsFn({ STEP_MINING })

    local settings = { planLevels = 20, planPicks = { { guid = "G1", profession = "Mining", goal = "x" } } }
    local ctx = ns2.PlanModel.Context({ skills = db, settings = settings, loggedGuid = "G1" })
    local model = ns2.PlanModel.Build(ctx)
    assert_eq(model.entries[1].pick.target, 30, "damaged goal replaced by skill plus levels")
    assert_eq(settings.planPicks[1].goal, 30, "replacement goal saved")
    _G.MehloMarket_LevelingStepsFor = nil
end

tests.maximum_rises_after_goal_set = function(_, assert_eq)
    local ns2 = loadAll(false)
    local db = world()
    _G.MehloMarket_LevelingStepsFor = F.stepsFn({ STEP_MINING })

    local settings = { planLevels = 20, planPicks = { { guid = "G1", profession = "Mining", goal = 90 } } }
    local ctx = ns2.PlanModel.Context({ skills = db, settings = settings, loggedGuid = "G1" })
    local model = ns2.PlanModel.Build(ctx)
    assert_eq(model.entries[1].pick.target, 75, "goal capped at the saved maximum")
    assert_eq(model.entries[1].pick.capped, true, "capping is reported")

    F.prof(db, "G1", "Mining", 10, 100, nil)
    local model2 = ns2.PlanModel.Build(ctx)
    assert_eq(model2.entries[1].pick.target, 90, "raised maximum shows the saved goal")
    assert_eq(model2.entries[1].pick.capped, false, "no capping once the maximum allows it")
    _G.MehloMarket_LevelingStepsFor = nil
end

tests.build_passes_crafter_held_stock_to_alternatives = function(_, assert_eq)
    local ns2 = loadAll(false)
    local db = world()
    _G.MehloMarket_LevelingStepsFor = F.stepsFn({ STEP_MINING })

    local savedBuy = _G.MehloMarket_BuyPriceFor
    local savedSale = _G.MehloMarket_SaleValueFor
    _G.MehloMarket_BuyPriceFor = function() return { unit = 1 } end
    -- The real sale value returns { unit = number, seen = number } or nil.
    _G.MehloMarket_SaleValueFor = function(id)
        if id == 2770 then return { unit = 7, seen = 1 } end
        return nil
    end

    local bags = F.bagsDB()
    F.hold(bags, "G1", "bags", 2770, 3)
    F.hold(bags, "G1", "bank", 2770, 2)
    F.hold(bags, "G1", "bags", 555, 4)
    F.hold(bags, "G2", "bags", 2770, 9)
    F.hold(bags, "G1", "mail", 777, 6)

    local seen = {}
    ns2.CheapestWay = { Alternatives = function(pick, skills, priceFn, saleFn, held)
        seen.pick = pick
        seen.held = held
        seen.saleFn = saleFn
        seen.calls = (seen.calls or 0) + 1
        return {}
    end }

    local ctx = ns2.PlanModel.Context({ skills = db, bags = bags, settings = { planPicks = { { guid = "G1", profession = "Mining", goal = 40 } } }, loggedGuid = "G1" })
    local model = ns2.PlanModel.Build(ctx)
    assert_eq(model.entries[1].pick.ok, true, "the pick plans")
    assert_eq(seen.calls, 1, "alternatives asked once")
    assert_eq(type(seen.held), "table", "held table passed")
    assert_eq(seen.held[2770], 5, "crafter bags plus bank, not another character")
    assert_eq(seen.held[555], 4, "other held item")
    assert_eq(seen.held[777], nil, "mail is not held")
    -- The sale function answers in plain copper numbers, unwrapped from
    -- the { unit = ... } shape the market global returns.
    assert_eq(type(seen.saleFn), "function", "sale function passed")
    assert_eq(seen.saleFn(2770), 7, "the sale value for the ore is its unit")
    assert_eq(seen.saleFn(1), nil, "an unpriced item has no sale value")

    _G.MehloMarket_BuyPriceFor = savedBuy
    _G.MehloMarket_SaleValueFor = savedSale
    _G.MehloMarket_LevelingStepsFor = nil
end

return tests
