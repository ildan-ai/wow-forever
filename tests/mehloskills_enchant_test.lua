-- Enchant flow tests: path coverage, Keep verdicts on enchant reagents, the audit skip, the ProfPane leveling row match and the PlanLeft formula / quest notes. Each test loads the real modules into a fresh namespace.
local tests = {}
-- Load modules into a fresh namespace; stub CreateFrame for market files, then restore the global.
local function load(prefix, files)
    if prefix == "MehloMarket" then
        _G.CreateFrame = function() return { RegisterEvent = function() end, SetScript = function() end } end
    end
    local ns2 = {}
    for _, file in ipairs(files) do
        local chunk = assert(loadfile(prefix .. "/" .. file), "cannot load " .. prefix .. "/" .. file)
        chunk(prefix, ns2)
    end
    _G.CreateFrame = nil
    return ns2
end
-- 1. Every integer skill in the span sits inside at least one path entry of the profession, so the route has no gaps.
function tests.PathsCoverTheGaps(_, assert_eq)
    local Paths = load("MehloMarket", { "Paths.lua" }).Paths
    assert(type(Paths) == "table" and type(Paths.entries) == "table", "Paths.lua did not define ns.Paths.entries")
    local function covered(prof, a, b)
        for s = a, b - 1 do
            local hit = false
            for _, e in ipairs(Paths.entries) do
                if e.prof == prof and e.from <= s and s < e.to then hit = true end
            end
            if not hit then return false end
        end
        return true
    end
    assert_eq(covered("Enchanting", 1, 125), true, "Enchanting 1-125 covered")
    assert_eq(covered("Enchanting", 125, 151), true, "Enchanting 125-151 covered")
    assert_eq(covered("Enchanting", 165, 250), true, "Enchanting 165-250 covered")
    assert_eq(covered("Enchanting", 270, 275), true, "Enchanting 270-275 covered")
    assert_eq(covered("Enchanting", 295, 300), true, "Enchanting 295-300 covered")
    assert_eq(covered("Blacksmithing", 255, 270), true, "Blacksmithing 255-270 covered")
    assert_eq(covered("Leatherworking", 265, 300), true, "Leatherworking 265-300 covered")
    assert_eq(covered("Engineering", 55, 57), true, "Engineering 55-57 covered")
end
local GUID = "Player-6925-0000000A"
local function makeSkillsDB(recipe)
    return { version = 1, characters = { [GUID] = {
        name = "Enchanter", surname = "One", faction = "Alliance", level = 40,
        professions = { Enchanting = {
            skill = 98, max = 150, skillAtScan = 98, recipes = { recipe } } },
    } } }
end
local function makeCtx(paths)
    return { paths = paths, playerGUID = GUID, bind = "unbound", itemName = function() return "x" end }
end
-- 2. An output-less enchant's reagent matches the saved recipe by spell id, so the holder keeps it.  3. A different enchant that also uses 10938 matches no path entry, so no keep.
local function enchantVerdict(ns2, recipeID, name)
    local recipe = { recipeID = recipeID, name = name, learned = true, r = { { id = 10938, qty = 1 } } }
    local snapshot = ns2.Keep.Snapshot(makeSkillsDB(recipe))
    return ns2.Keep.Verdict(snapshot, 10938, makeCtx(ns2.Paths))
end
function tests.KeepWantsEnchantReagents(_, assert_eq)
    local ns2 = load("MehloMarket", { "Paths.lua", "Data.lua", "Keep.lua" })
    local verdict = enchantVerdict(ns2, 7426, "Enchant Chest - Minor Absorption")
    assert(verdict ~= nil, "a verdict exists for the enchant reagent")
    assert_eq(verdict.kind, "keep", "the enchanting character keeps the reagent")
    assert_eq(verdict.make, "Enchant Chest - Minor Absorption",
        "keep names the enchant the reagent serves")
end
function tests.KeepDoesNotMatchAnotherEnchantByMissingOutput(_, assert_eq)
    local ns2 = load("MehloMarket", { "Paths.lua", "Data.lua", "Keep.lua" })
    local verdict = enchantVerdict(ns2, 7788, "Enchant Weapon - Minor Striking")
    assert(verdict == nil or verdict.kind ~= "keep",
        "a mismatched enchant recipe does not yield a keep")
end
-- 4. Audit: an enchant entry has no output item, so only its reagents are checked and a resolvable reagent produces no problems.
function tests.AuditSkipsMissingOutput(_, assert_eq)
    local Keep = load("MehloMarket", { "Data.lua", "Keep.lua" }).Keep
    local result = Keep.Audit(
        { entries = { { recipe = "E", spell = 1, r = { { id = 10938, n = 1 } } } } },
        function(id) if type(id) == "number" then return id end end,
        function() return "other" end)
    assert_eq(#result, 0, "an enchant entry with a good reagent audits clean")
end
-- 5. The leveling row matches an enchant step only when the spell id or recipe name matches the viewed recipe.
function tests.ProfPaneLevelingRowMatchesOnlyItsEnchant(_, assert_eq)
    local ns2 = load("MehloSkills", { "Stock.lua", "Knowers.lua",
        "RecipeMaterials.lua", "RecipePane.lua", "ProfFormat.lua",
        "ProfMaterials.lua", "ProfPane.lua" })
    local steps = { { recipe = "Enchant Chest - Minor Absorption", spell = 7426, from = 70, to = 109 } }
    local function model(recipeID, name)
        local bagsDB = { characters = {} }
        local ctx = {
            recipe = { recipeID = recipeID, name = name, learned = true,
                r = { { id = 10938, qty = 1 } } },
            professionName = "Enchanting", guid = GUID, loggedGuid = GUID,
            profession = { skill = 98, max = 150, skillAtScan = 98, recipes = {} },
            skillsDB = { characters = {} }, bagsDB = bagsDB, now = 1000000,
            api = { ItemName = function() return "x" end, ItemIcon = function(id) return 133000 + id end },
            ext = { steps = function() return steps end },
        }
        ctx.index = ns2.Stock.Build(bagsDB)
        ctx.memo = ns2.Stock.Memo(ctx.index, ctx.guid)
        return ns2.ProfPane.Model(ctx)
    end
    local function levelingRow(out)
        for _, line in ipairs(out.lines) do
            if line.kind == "row" and line.left == "Leveling route" then return line end
        end
    end
    assert_eq(levelingRow(model(7788, "Enchant Weapon - Minor Striking")), nil,
        "another enchant's step gives no leveling row")
    local found = levelingRow(model(7426, "Enchant Chest - Minor Absorption"))
    assert(found ~= nil, "the matching enchant step gives a leveling row")
    assert_eq(found.right, "skill 70 to 109", "the row shows the step range")
end
-- 6. Plan rows hang a formula note and a quest note under their step.
function tests.PlanRowsShowFormulaAndQuest(_, assert_eq)
    local ns2 = load("MehloSkills", { "Stock.lua", "Plan.lua", "ProfFormat.lua",
        "PlanPicks.lua", "PlanModel.lua", "PlanTips.lua", "PlanLeft.lua" })
    local ctx = { skills = { characters = { G1 = { name = "Mehl", surname = "Oc",
        class = "WARRIOR", level = 20, professions = { Enchanting = { skill = 125, max = 300,
        skillAtScan = 125, recipes = {} } } } } }, steps = function() return {} end,
        levels = 20, loggedGuid = "G1", selectedGuid = "G1",
        itemName = function() return "x" end }
    local model = { result = { picks = { {
        ok = true, guid = "G1", profession = "Enchanting",
        from = 125, target = 270, capped = false, noSteps = false,
        steps = {
            { from = 125, to = 150, recipe = "E", minCrafts = 25, known = "no",
                formula = "Kithas, Orgrimmar", startsAt = 125, needs = {} },
            { from = 255, to = 270, recipe = "B", minCrafts = 15, known = "no",
                quest = "Comes from a quest at level 50 in Tanaris.",
                startsAt = 255, needs = {} },
        },
        gaps = {} } }, contested = {}, craft = {} } }
    local rows = ns2.PlanLeft.Rows(model, ctx)
    local formula, quest
    for _, row in ipairs(rows) do
        if row.left == "Formula: Kithas, Orgrimmar" then formula = row end
        if row.left == "Not learned. It comes from a quest." then quest = row end
    end
    assert(formula ~= nil and quest ~= nil, "the formula and quest note rows exist")
end
return tests
