local ns = ...

local fixture = loadfile("tests/mehloskills_plan_fixture.lua")
assert(fixture, "cannot load plan fixture")
local F = fixture()

_ = ns

local tests = {}

-- Load the modules under test into a fresh namespace, in dependency
-- order, the way the game loads them into one shared table. PlanTips
-- goes last because it reads the others at call time.
local FILES = {
    "MehloSkills/Stock.lua",
    "MehloSkills/Plan.lua",
    "MehloSkills/ProfFormat.lua",
    "MehloSkills/PlanPicks.lua",
    "MehloSkills/PlanModel.lua",
    "MehloSkills/PlanTips.lua",
}

local function loadAll()
    local ns2 = {}
    for _, file in ipairs(FILES) do
        local chunk = loadfile(file)
        assert(chunk, "cannot load " .. file)
        chunk("MehloSkills", ns2)
    end
    return ns2
end

-- The planner result the contested tests are hand computed against:
-- two picks wanting the same bars, one contested entry and one craft
-- entry that makes more of the item.
local BASE_RESULT = {
    picks = {
        {
            ok = true,
            guid = "G1",
            profession = "Blacksmithing",
            steps = { { needs = { { item = 2841, need = 40 } } } },
        },
        {
            ok = true,
            guid = "G2",
            profession = "Engineering",
            steps = { { needs = { { item = 2841, need = 24 } } } },
        },
    },
    contested = {
        {
            item = 2841,
            first = { pick = 1, guid = "G1", got = 15 },
            later = { pick = 2, guid = "G2", wanted = 24, got = 0 },
        },
    },
    craft = { { out = 2841, crafts = 25, makes = 2 } },
}

-- Shared world: a warrior and a rogue, the warrior holding 15 of the
-- contested item across bags and bank, and a ctx wired to plain test
-- name and icon sources.
local function world()
    local db = {}
    local rec1 = F.char(db, "G1", "Mehl", "Oc")
    rec1.class = "WARRIOR"
    local rec2 = F.char(db, "G2", "Mehl", "Oa")
    rec2.class = "ROGUE"
    local bags = F.bagsDB()
    F.hold(bags, "G1", "bags", 2841, 14)
    F.hold(bags, "G1", "bank", 2841, 1)
    local ns2 = loadAll()
    local ctx = {
        skills = db,
        bags = bags,
        stock = F.stock(bags),
        loggedGuid = "G1",
        itemName = function() return "Bronze Bar" end,
        itemIcon = function() return 134 end,
    }
    local model = { picks = {}, result = F.copy(BASE_RESULT) }
    return ns2, ctx, model
end

tests.floor_builds_the_minimum_text = function(_, assert_eq)
    local ns2 = loadAll()

    local tip = ns2.PlanTips.Floor(12)
    assert_eq(tip.title, "At least 12 crafts", "plural title for twelve")
    assert_eq(tip.lines[1],
        "One skill point per craft. A recipe that is yellow or green for this character gives fewer points, so you may need more crafts.",
        "exact floor sentence")

    assert_eq(ns2.PlanTips.Floor(1).title, "At least 1 craft", "singular title for one")

    assert_eq(ns2.PlanTips.Floor(0), nil, "zero crafts give no tip")
    assert_eq(ns2.PlanTips.Floor("x"), nil, "a non number gives no tip")
end

tests.nosteps_names_the_excluded_profession = function(_, assert_eq)
    local ns2 = loadAll()

    local tip = ns2.PlanTips.NoSteps("Herbalism")
    assert_eq(tip.title, "Herbalism", "title is the profession")
    assert_eq(tip.lines[1], "Mehlo has no leveling steps for Herbalism. It stays out of the plan.",
        "exact exclusion sentence")

    assert_eq(ns2.PlanTips.NoSteps(""), nil, "empty name gives no tip")
    assert_eq(ns2.PlanTips.NoSteps(5), nil, "a non string gives no tip")
end

tests.gap_reports_the_uncovered_range = function(_, assert_eq)
    local ns2 = loadAll()

    local tip = ns2.PlanTips.Gap("Enchanting", 98, 109, true)
    assert_eq(tip.title, "No step in the route, 98 to 109", "range in the title")
    assert_eq(tip.lines[1],
        "No checked guide route covers these skill points for Enchanting. The plan does not guess one. It plans from 109.",
        "planned tail names the far end")

    local plain = ns2.PlanTips.Gap("Enchanting", 98, 109, false)
    assert_eq(plain.lines[1],
        "No checked guide route covers these skill points for Enchanting. The plan does not guess one.",
        "no tail when nothing is planned")

    assert_eq(ns2.PlanTips.Gap(nil, 1, 2, true), nil, "missing profession gives no tip")
    assert_eq(ns2.PlanTips.Gap("X", "a", 2, true), nil, "a non number from gives no tip")
end

tests.contested_full_tip = function(_, assert_eq)
    local ns2, ctx, model = world()
    local c = model.result.contested[1]

    local tip = ns2.PlanTips.Contested(model, ctx, c)
    assert_eq(tip.title, "Bronze Bar", "item name as title")
    assert_eq(tip.icon, 134, "icon from the name source")
    assert_eq(tip.lines[1], "2 plans want it. Each held unit is given out once.",
        "exact want line")

    assert_eq(#tip.blocks, 3, "three blocks with stock present")

    local wanted = tip.blocks[1]
    assert_eq(wanted.heading, "Wanted, in pick order", "wanted heading")
    assert_eq(wanted.rows[1][1], "|cffc79c6eMehl Oc, Blacksmithing|r", "first want row left")
    assert_eq(wanted.rows[1][2], "40", "first want row right")
    assert_eq(wanted.rows[2][1], "|cfffff569Mehl Oa, Engineering|r", "second want row left")
    assert_eq(wanted.rows[2][2], "24", "second want row right")
    assert_eq(wanted.total[1], "Total", "wanted total left")
    assert_eq(wanted.total[2], "64", "wanted total right")

    local held = tip.blocks[2]
    assert_eq(held.heading, "Held", "held heading")
    assert_eq(held.rows[1][1], "|cffc79c6eMehl Oc|r|cff808080 (you)|r", "viewer painted and marked")
    assert_eq(held.rows[1][2], "15 (bags 14, bank 1)", "held parts in place order")
    assert_eq(held.total[1], "Total", "held total left")
    assert_eq(held.total[2], "15", "held total right")

    local given = tip.blocks[3]
    assert_eq(given.heading, "Given out", "given heading")
    assert_eq(given.rows[1][1], "|cffc79c6eMehl Oc|r", "first given row left")
    assert_eq(given.rows[1][2], "gets 15, short 25", "first given row right")
    assert_eq(given.rows[2][1], "|cfffff569Mehl Oa|r", "second given row left")
    assert_eq(given.rows[2][2], "gets 0, short 24", "second given row right")

    assert_eq(tip.foot, "Short 49. The plan crafts 25 times (makes 50).", "foot names short and crafts")
end

tests.contested_without_stock_drops_the_held_block = function(_, assert_eq)
    local ns2, ctx, model = world()
    ctx.stock = nil

    local tip = ns2.PlanTips.Contested(model, ctx, model.result.contested[1])
    assert_eq(#tip.blocks, 2, "no stock means two blocks")
    assert_eq(tip.blocks[2].heading, "Given out", "given out block still last")
end

tests.contested_foot_variants = function(_, assert_eq)
    local ns2, ctx, model = world()
    model.result.craft = {}

    local shortOnly = ns2.PlanTips.Contested(model, ctx, model.result.contested[1])
    assert_eq(shortOnly.foot, "Short 49.", "no craft entry trims the foot")

    local fullyServed = F.copy(BASE_RESULT)
    fullyServed.craft = {}
    fullyServed.contested[1].first.got = 40
    fullyServed.contested[1].later.got = 24
    local model2 = { picks = {}, result = fullyServed }
    local tip2 = ns2.PlanTips.Contested(model2, ctx, model2.result.contested[1])
    assert_eq(tip2.foot, nil, "fully served and uncrafted gives no foot")
end

tests.contested_survives_junk = function(_, assert_eq)
    local ns2, ctx, model = world()
    local c = model.result.contested[1]

    assert_eq(ns2.PlanTips.Contested(nil, ctx, c), nil, "no model gives no tip")
    assert_eq(ns2.PlanTips.Contested(model, ctx, nil), nil, "no entry gives no tip")
    assert_eq(ns2.PlanTips.Contested({ result = "x" }, ctx, {}), nil, "junk result gives no tip")

    local errName = F.copy(ctx)
    errName.itemName = function() error("boom") end
    local tipName = ns2.PlanTips.Contested(model, errName, c)
    assert_eq(tipName.title, "item 2841", "erroring name falls back to the id")

    local errIcon = F.copy(ctx)
    errIcon.itemIcon = function() error("boom") end
    local tipIcon = ns2.PlanTips.Contested(model, errIcon, c)
    assert_eq(tipIcon.icon, nil, "erroring icon gives no icon")
end

return tests
