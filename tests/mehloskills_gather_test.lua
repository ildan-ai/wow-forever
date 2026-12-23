local ns = ...

-- Every test loads a fresh namespace; GatherData only when the file exists.
local function fresh(...)
    local ns2 = {}
    local gather = loadfile("MehloSkills/GatherData.lua")
    if gather ~= nil then gather("MehloSkills", ns2) end
    for _, name in ipairs({ ... }) do
        local chunk = loadfile("MehloSkills/" .. name .. ".lua")
        assert(chunk, "cannot load MehloSkills/" .. name .. ".lua")
        chunk("MehloSkills", ns2)
    end
    return ns2
end

-- One character G with the given profession, a pick spanning `levels` points.
local function build(ns2, professionName, skill, max, faction, entries, levels)
    local skills = { characters = { G = { name = "Mehl", surname = "Oc",
        faction = faction, level = 20,
        professions = { [professionName] = { skill = skill, max = max, recipes = {} } } } } }
    return ns2.Plan.Build({ skills = skills, steps = function(p) return entries end,
        picks = { { guid = "G", profession = professionName, levels = levels } } })
end

local smelting = {
    { recipe = "Silver Bar", out = 2842, from = 105, to = 120, r = { { id = 2775, n = 1 } } },
    { recipe = "Iron Bar", out = 3575, from = 125, to = 138, r = { { id = 2772, n = 1 } } },
}

local tests = {}

function tests.GatherFillsOnlyTheSmeltingGaps(_, assert_eq)
    local pick = build(fresh("Plan"), "Mining", 117, 150, "Horde", smelting, 33).picks[1]
    assert_eq(#pick.gaps, 0, "no gaps stay open")
    assert_eq(#pick.steps, 4, "two crafts plus two gather steps")
    assert_eq(pick.steps[1].recipe, "Silver Bar", "the first smelting craft")
    assert_eq(pick.steps[2].recipe, "Mine Tin and Silver: The Barrens, Ashenvale", "the gap is gathered")
    assert_eq(pick.steps[2].from, 120, "the gather step starts at 120")
    assert_eq(pick.steps[2].to, 125, "the gather step ends at 125")
    assert_eq(pick.steps[2].gather, true, "the fill step is a gather step")
    assert_eq(pick.steps[3].recipe, "Iron Bar", "the second smelting craft")
    assert_eq(pick.steps[4].recipe, "Mine Iron: Thousand Needles", "the second gap is gathered")
    assert_eq(pick.steps[4].from, 138, "the second gather starts at 138")
    assert_eq(pick.steps[4].to, 150, "the second gather ends at 150")
    assert_eq(pick.steps[4].zoneNote, "(25-35)", "the zone level warning shows")
end

function tests.GatherStepsNeverEnterTheShoppingLists(_, assert_eq)
    local result = build(fresh("Plan"), "Mining", 117, 150, "Horde", smelting, 33)
    local ids = {}
    for _, entry in ipairs(result.buy) do ids[entry.item] = true end
    for _, entry in ipairs(result.unpriced) do ids[entry.item] = true end
    assert_eq(ids[2775], true, "Silver Bar's reagent is listed")
    assert_eq(ids[2772], true, "Iron Bar's reagent is listed")
    local count = 0
    for _ in pairs(ids) do count = count + 1 end
    assert_eq(count, 2, "nothing gathered is bought or unpriced")
    for _, entry in ipairs(result.learn) do
        assert_eq(string.sub(entry.recipe, 1, 5) ~= "Mine ", true, "no gather step asks to be learned")
    end
    assert_eq(#result.craft, 0, "gathering plans no crafts")
end

function tests.HerbalismSaysFromWhichSkill(_, assert_eq)
    local pick = build(fresh("Plan"), "Herbalism", 83, 150, "Horde", nil, 67).picks[1]
    assert_eq(pick.steps[1].recipe,
        "Briarthorn, Stranglekelp from 85, Bruiseweed from 100: Silverpine Forest",
        "the first herb band names its herbs")
    assert_eq(pick.steps[2].recipe,
        "Wild Steelbloom, Kingsblood from 125: Stonetalon Mountains",
        "the second herb band names its herbs")
    assert_eq(pick.noSteps, false, "Herbalism has steps")
    assert_eq(#pick.gaps, 0, "Herbalism fills the whole span")
end

function tests.SkinningNamesTheWyverns(_, assert_eq)
    local step = build(fresh("Plan"), "Skinning", 202, 225, "Horde", nil, 23).picks[1].steps[1]
    assert_eq(step.recipe, "Highperch wyverns (28-31): Thousand Needles", "the creature is named")
    assert_eq(step.from, 202, "the step starts at the skill")
    assert_eq(step.to, 225, "the step ends at the target")
end

function tests.AllianceSeesOnlyContestedZones(_, assert_eq)
    local mining = build(fresh("Plan"), "Mining", 70, 150, "Alliance", nil, 80)
    assert_eq(mining.picks[1].steps[1].recipe, "Mine Tin and Silver from 75: Ashenvale",
        "only the contested ore zone shows")
    local skinning = build(fresh("Plan"), "Skinning", 100, 150, "Alliance", nil, 10)
    assert_eq(skinning.picks[1].steps[1].recipe, "Skin beasts", "a Horde-only zone drops the label")
end

function tests.PlanPicksOffersGatheringProfessions(_, assert_eq)
    local has = fresh("PlanPicks").PlanPicks.HasSteps
    assert_eq(has(function() return nil end, "Herbalism"), true, "GatherData covers Herbalism")
    assert_eq(has(function() return nil end, "Fishing"), false, "GatherData does not cover Fishing")
end

function tests.AProfessionWithNoDataStaysOut(_, assert_eq)
    local pick = build(fresh("Plan"), "Fishing", 10, 75, "Horde", nil, 10).picks[1]
    assert_eq(pick.noSteps, true, "Fishing has no steps at all")
end

function tests.NoCheaperCraftBeatsGathering(_, assert_eq)
    local ns2 = fresh("CheapestWay")
    local pick = { guid = "G", profession = "Mining", steps = {
        { from = 120, to = 125, gather = true, recipe = "Mine Iron", needs = {} } } }
    local skills = { characters = { G = { professions = { Mining = { skill = 120, max = 150,
        recipes = { { learned = true, diff = 0, name = "Copper Bar", out = 2840,
            r = { { id = 2770, qty = 1 } } } } } } } } }
    local result = ns2.CheapestWay.Alternatives(pick, skills,
        function() return { unit = 1 } end, function() return 100000 end, nil)
    assert_eq(type(result), "table", "the answer is a table")
    assert_eq(next(result) == nil, true, "a gather step admits no alternative")
end

function tests.EnchantIsKnownBySpellId(_, assert_eq)
    local ns2 = fresh("Plan")
    local entries = { { recipe = "Enchant Chest - Minor Absorption", spell = 7426,
        from = 70, to = 109, r = { { id = 10938, n = 1 } } } }
    local skills = { characters = { G = { name = "Mehl", surname = "Oc", faction = "Horde",
        level = 20, professions = { Enchanting = { skill = 98, max = 150, recipes = {
            { recipeID = 7426, name = "other name", learned = true } } } } } } }
    local result = ns2.Plan.Build({ skills = skills, steps = function(p) return entries end,
        picks = { { guid = "G", profession = "Enchanting", levels = 20 } } })
    local step = result.picks[1].steps[1]
    assert_eq(step.known, "yes", "the spell id matches a learned recipe")
    assert_eq(step.spell, 7426, "the spell id is carried on the step")
end

function tests.FormulaShowsOnlyToItsFaction(_, assert_eq)
    local ns2 = fresh("Plan")
    local entries = { { recipe = "E", formula = "Kithas, Orgrimmar", formulaFaction = "Horde",
        spell = 7793, from = 125, to = 150, r = { { id = 10938, n = 4 } } } }
    local horde = build(ns2, "Enchanting", 120, 150, "Horde", entries, 30)
    assert_eq(horde.picks[1].steps[1].formula, "Kithas, Orgrimmar", "the Horde sees its vendor")
    local alliance = build(ns2, "Enchanting", 120, 150, "Alliance", entries, 30)
    assert_eq(alliance.picks[1].steps[1].formula, nil, "the Alliance does not see a Horde vendor")
end

return tests
