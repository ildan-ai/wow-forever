local ns = ...

-- The worth making rows of the recipe detail model: the upgrade,
-- leveling and sale hints, and how each one silently drops out when its
-- extension answer is missing, junk or throwing. ProfPane.lua does not
-- exist yet, so every test here fails until it lands. Part two of
-- three; tests 1 to 9 live in another file. Real modules load beside
-- the new one so expected strings are built with ProfFormat.

local ns2 = {}
for _, file in ipairs({
    "Stock.lua", "Knowers.lua", "RecipeMaterials.lua", "RecipePane.lua",
    "ProfFormat.lua", "ProfMaterials.lua", "ProfPane.lua",
}) do
    local chunk = loadfile("MehloSkills/" .. file)
    assert(chunk, "cannot load MehloSkills/" .. file)
    chunk("MehloSkills", ns2)
end
assert(type(ns2.ProfPane) == "table", "ProfPane.lua did not define ns.ProfPane")
assert(type(ns2.ProfPane.Model) == "function", "ProfPane.lua did not define ProfPane.Model")

local Stock = ns2.Stock
local ProfFormat = ns2.ProfFormat
local Model = ns2.ProfPane.Model

local tests = {}

-- Fixture: five characters; Oc is viewed and logged in every test.
local NOW = 1000000
local OC = "Player-6925-0000000A"
local OD = "Player-6925-0000000B"

local CHAR = {
    [OC] = { name = "Mehl", surname = "Oc", class = "WARRIOR" },
    [OD] = { name = "Mehl", surname = "Od", class = "PALADIN" },
    ["Player-6925-0000000C"] = { name = "Mehl", surname = "On", class = "HUNTER" },
    ["Player-6925-0000000D"] = { name = "Mehl", surname = "Os", class = "MAGE" },
    ["Player-6925-0000000E"] = { name = "Mehl", surname = "Ot", class = "PRIEST" },
}

local skillsDB = { characters = {} }
for guid, spec in pairs(CHAR) do
    skillsDB.characters[guid] = { name = spec.name, surname = spec.surname, class = spec.class }
end

local NAMES = { [2841] = "Bronze Bar", [8050] = "Bronze Mace" }

-- A saved bag record; leaving bagItems out means never scanned.
local function recordFor(guid, spec)
    local record = {
        bankItems = spec.bank or {},
        mailItems = {},
        lastSeen = spec.lastSeen or (NOW - 3600),
    }
    if spec.bags then
        record.bagItems = spec.bags
    end
    -- Bank proof is the default; tests opt out with bankSeen false.
    if spec.bankSeen ~= false then
        record.bankSeen = true
        record.bankScannedAt = spec.bankScannedAt or (NOW - 7200)
    end
    -- The class rides on the bag record too, as the fixture promises.
    for key, value in pairs(CHAR[guid]) do
        record[key] = value
    end
    return record
end

-- Every guid joins the bag database; a test only overrides holdings.
local function allChars(holdings)
    local specs = { [OC] = {}, [OD] = {}, ["Player-6925-0000000C"] = {},
        ["Player-6925-0000000D"] = {}, ["Player-6925-0000000E"] = {} }
    for guid, extra in pairs(holdings or {}) do
        for key, value in pairs(extra) do
            specs[guid][key] = value
        end
    end
    return specs
end

-- The difficulty stub stands in for the UI's UI.RecipeDifficulty.
local function difficulty(diff)
    if diff == 3 then return "Grey", "808080" end
    if diff == 2 then return "Yellow", "ffff00" end
    return "Orange", "ff8040"
end

-- The default recipe: a learned smithing item taking five bars.
local function baseRecipe()
    return {
        name = "Bronze Mace",
        out = 8050,
        learned = true,
        diff = 3,
        r = { { id = 2841, qty = 5 } },
    }
end

-- The ctx under test: real Stock index and memo, stubbed api, and any
-- per test overrides copied on top (false means nil).
local function ctxFor(overrides)
    overrides = overrides or {}
    local bagsDB = { characters = {} }
    for guid, spec in pairs(allChars(overrides.holdings)) do
        bagsDB.characters[guid] = recordFor(guid, spec)
    end
    local ctx = {
        recipe = baseRecipe(),
        professionName = "Blacksmithing",
        profession = { skill = 100, max = 300, skillAtScan = 100, recipes = {} },
        guid = OC,
        loggedGuid = OC,
        skillsDB = skillsDB,
        bagsDB = bagsDB,
        now = NOW,
        api = {
            ItemName = function(id) return NAMES[id] end,
            ItemIcon = function(id) return 133000 + id end,
        },
        ext = {},
    }
    ctx.index = Stock.Build(bagsDB)
    ctx.memo = Stock.Memo(ctx.index, ctx.guid)
    for key, value in pairs(overrides) do
        if key ~= "holdings" then
            if value == false then ctx[key] = nil else ctx[key] = value end
        end
    end
    return ctx
end

-- The index of the Worth making heading, or nil when it is absent.
local function worthHeadingAt(out)
    for i, line in ipairs(out.lines) do
        if line.kind == "heading" and line.left == "Worth making?" then
            return i
        end
    end
    return nil
end

-- The rows after the Worth making heading. Slicing matters because the
-- can make and buy rows above it are row lines too.
local function worthRows(out)
    local rows = {}
    local at = worthHeadingAt(out)
    if at == nil then
        return rows
    end
    for i = at + 1, #out.lines do
        if out.lines[i].kind == "row" then
            rows[#rows + 1] = out.lines[i]
        end
    end
    return rows
end

tests.worth_all_three = function(_, assert_eq)
    -- The recipe must craft the item the steps list routes through.
    local recipe = baseRecipe()
    recipe.out = 2868
    local seenUpgradeArgs = nil
    local ctx = ctxFor({
        recipe = recipe,
        ext = {
            upgrade = function(itemID, crafter)
                seenUpgradeArgs = { itemID = itemID, crafter = crafter }
                return { slot = "Wrist", who = {
                    { guid = OC, seen = NOW - 86400 }, { guid = OD, seen = NOW - 3600 } } }
            end,
            steps = function() return { { out = 2868, from = 95, to = 100 },
                { out = 7777, from = 1, to = 2 }, { out = 2868, from = 115, to = 126 } } end,
            sale = function() return { unit = 570, seen = NOW - 86400 } end,
        },
    })
    local out = Model(ctx)
    assert_eq(type(out), "table", "a usable ctx builds a model")
    assert_eq(seenUpgradeArgs.itemID, 2868, "upgrade is asked about the recipe output")
    assert_eq(seenUpgradeArgs.crafter, OC, "a learned recipe names its owner as crafter")
    local at = worthHeadingAt(out)
    assert_eq(type(at), "number", "three live hints open the worth section")
    assert_eq(out.lines[at].gap, true, "the worth heading is never the first line")
    local rows = worthRows(out)
    assert_eq(#rows, 3, "one row per live hint, in upgrade, steps, sale order")
    assert_eq(rows[1].left, "Wrist upgrade for "
        .. ProfFormat.Join({ ProfFormat.Who(ctx, OC), ProfFormat.Who(ctx, OD) }),
        "the upgrade left names the slot and both wearers")
    assert_eq(rows[1].right, ProfFormat.Grey("gear seen "
        .. ProfFormat.Age(NOW, NOW - 86400)), "the upgrade right ages the oldest seen")
    assert_eq(rows[2].left, "Leveling route", "the steps row is the leveling route")
    assert_eq(rows[2].right, "skill 95 to 100, 115 to 126",
        "the route keeps the matching entries in list order")
    assert_eq(rows[3].left, "Sells for, after the cut "
        .. ProfFormat.Grey("(" .. ProfFormat.Age(NOW, NOW - 86400) .. ")"),
        "the sale left carries the cut wording and the price age")
    assert_eq(rows[3].right, ProfFormat.Money(570), "the sale right prices the unit")
end

tests.worth_each_alone = function(_, assert_eq)
    -- Case one: only the upgrade hint answers, so exactly one row.
    local ctxOne = ctxFor({ ext = { upgrade = function() return {
        slot = "Belt", who = { { guid = OD, seen = NOW - 3600 } },
    } end } })
    local outOne = Model(ctxOne)
    local rowsOne = worthRows(outOne)
    assert_eq(#rowsOne, 1, "a lone upgrade still opens the section")
    assert_eq(rowsOne[1].left, "Belt upgrade for "
        .. ProfFormat.Join({ ProfFormat.Who(ctxOne, OD) }),
        "a single wearer reads without a list of names")
    assert_eq(rowsOne[1].right, ProfFormat.Grey("gear seen "
        .. ProfFormat.Age(NOW, NOW - 3600)), "the age comes from the one seen stamp")

    -- Case two: only the leveling route answers.
    local outTwo = Model(ctxFor({ ext = { steps = function() return {
        { out = 2868, from = 1, to = 2 },
        { out = 8050, from = 100, to = 110 },
    } end } }))
    local rowsTwo = worthRows(outTwo)
    assert_eq(#rowsTwo, 1, "a lone route still opens the section")
    assert_eq(rowsTwo[1].left, "Leveling route", "the steps row keeps its label")
    assert_eq(rowsTwo[1].right, "skill 100 to 110", "only the matching entry survives")

    -- Case three: only the sale price answers.
    local outThree = Model(ctxFor({ ext = { sale = function()
        return { unit = 250, seen = NOW - 86400 } end } }))
    local rowsThree = worthRows(outThree)
    assert_eq(#rowsThree, 1, "a lone price still opens the section")
    assert_eq(rowsThree[1].left, "Sells for, after the cut "
        .. ProfFormat.Grey("(" .. ProfFormat.Age(NOW, NOW - 86400) .. ")"),
        "the sale row keeps its wording alone")
    assert_eq(rowsThree[1].right, ProfFormat.Money(250), "the sale row prices the unit")
end

tests.worth_gone_when_none = function(_, assert_eq)
    -- Each case is one way all three hints can fail to produce a row.
    local cases = {
        { label = "missing functions", ext = {} },
        { label = "nil answers", ext = { upgrade = function() return nil end,
            steps = function() return nil end, sale = function() return nil end } },
        { label = "junk answers", ext = { upgrade = function() return "not a table" end,
            steps = function() return 42 end, sale = function() return { who = {} } end } },
        { label = "no match and zero", ext = {
            upgrade = function() return { slot = "Wrist", who = {} } end,
            steps = function() return { { out = 1, from = 1, to = 2 } } end,
            sale = function() return { unit = 0, seen = NOW } end } },
    }
    for i, plan in ipairs(cases) do
        local out = Model(ctxFor({ ext = plan.ext }))
        assert_eq(type(out), "table", "case " .. i .. " still builds a model")
        assert_eq(worthHeadingAt(out), nil,
            "case " .. i .. " (" .. plan.label .. ") shows no worth heading")
    end
end

-- A stub that always throws, standing in for a broken extension.
local function throwing()
    error("boom")
end

-- The full set of answers, so each case can break exactly one of them.
local function fullExt(breaks)
    return {
        upgrade = breaks.upgrade and throwing or function()
            return { slot = "Wrist", who = { { guid = OC, seen = NOW - 86400 } } }
        end,
        steps = breaks.steps and throwing
            or function() return { { out = 8050, from = 95, to = 100 } } end,
        sale = breaks.sale and throwing
            or function() return { unit = 570, seen = NOW - 86400 } end,
    }
end

tests.ext_throws_each_alone = function(_, assert_eq)
    -- Case one: a throwing upgrade leaves the route and sale rows.
    local outOne = Model(ctxFor({ ext = fullExt({ upgrade = true }) }))
    local rowsOne = worthRows(outOne)
    assert_eq(#rowsOne, 2, "a thrown upgrade leaves two rows")
    assert_eq(rowsOne[1].left, "Leveling route", "the route row survives a thrown upgrade")
    assert_eq(rowsOne[2].right, ProfFormat.Money(570), "the sale row survives too")

    -- Case two: a throwing steps leaves upgrade and sale.
    local ctxTwo = ctxFor({ ext = fullExt({ steps = true }) })
    local outTwo = Model(ctxTwo)
    local rowsTwo = worthRows(outTwo)
    assert_eq(#rowsTwo, 2, "a thrown steps leaves two rows")
    assert_eq(rowsTwo[1].left, "Wrist upgrade for "
        .. ProfFormat.Join({ ProfFormat.Who(ctxTwo, OC) }), "upgrade survives steps")

    -- Case three: a throwing sale leaves upgrade and steps.
    local ctxThree = ctxFor({ ext = fullExt({ sale = true }) })
    local outThree = Model(ctxThree)
    local rowsThree = worthRows(outThree)
    assert_eq(#rowsThree, 2, "a thrown sale leaves two rows")
    assert_eq(rowsThree[1].left, "Wrist upgrade for "
        .. ProfFormat.Join({ ProfFormat.Who(ctxThree, OC) }), "upgrade survives sale")
    assert_eq(rowsThree[2].left, "Leveling route", "route survives sale")

    -- Case four: all three throwing means no section at all.
    local allThrow = { upgrade = true, steps = true, sale = true }
    local outFour = Model(ctxFor({ ext = fullExt(allThrow) }))
    assert_eq(worthHeadingAt(outFour), nil, "all three throwing gives no worth heading")
    assert_eq(#worthRows(outFour), 0, "all three throwing gives no rows")

    -- Case five: ext missing entirely is quiet and section free.
    local outFive = Model(ctxFor({ ext = false }))
    assert_eq(worthHeadingAt(outFive), nil, "a missing ext gives no worth heading")
end

tests.upgrade_age_unknown = function(_, assert_eq)
    -- Case one: a wearer without a seen stamp cannot be aged.
    local outOne = Model(ctxFor({ ext = { upgrade = function() return {
        slot = "Chest", who = { { guid = OC } },
    } end } }))
    local rowsOne = worthRows(outOne)
    assert_eq(#rowsOne, 1, "a stampless wearer still earns the upgrade row")
    assert_eq(rowsOne[1].right, ProfFormat.Grey("gear age unknown"),
        "a missing seen reads as an unknown gear age")

    -- Case two: with no now at all even a stamped wearer cannot be aged.
    local outTwo = Model(ctxFor({ now = false, ext = { upgrade = function() return {
        slot = "Chest", who = { { guid = OC, seen = NOW - 3600 } },
    } end } }))
    local rowsTwo = worthRows(outTwo)
    assert_eq(#rowsTwo, 1, "a missing now still earns the upgrade row")
    assert_eq(rowsTwo[1].right, ProfFormat.Grey("gear age unknown"),
        "a missing now reads as an unknown gear age too")
end

return tests