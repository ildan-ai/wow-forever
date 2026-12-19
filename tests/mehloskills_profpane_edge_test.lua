local ns = ...

-- The edge cases of the recipe detail model: the unlearned upgrade
-- call, minimal saved records, an uncached reagent name, a missing bag
-- addon, the makers wiring, and damaged inputs. ProfPane.lua does not
-- exist yet, so every test here fails until it lands. Part three of
-- three; tests 1 to 9 live in another file. Real modules load beside
-- the new one so expected strings are built with ProfFormat and the
-- stock counts come from the real index code, never from a stub.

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

-- A fresh database per call, so injected professions cannot leak into
-- the next test through shared tables.
local function makeSkills()
    local skillsDB = { characters = {} }
    for guid, spec in pairs(CHAR) do
        skillsDB.characters[guid] = {
            name = spec.name, surname = spec.surname, class = spec.class,
        }
    end
    return skillsDB
end

-- Names come from the api stub, so any stable id works here.
local NAMES = { [2841] = "Bronze Bar", [2838] = "Tin Ore",
    [3466] = "Tin Bar", [8050] = "Bronze Mace" }

local function item(itemID, count)
    return { itemID = itemID, count = count }
end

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

-- The default recipe: a learned smithing item taking five Bronze Bars.
local function baseRecipe()
    return {
        name = "Bronze Mace",
        out = 8050,
        learned = true,
        diff = 3,
        r = { { id = 2841, qty = 5 } },
    }
end

-- The ctx under test: real Stock index and memo, stubbed api, and per
-- test overrides copied on top (false means nil).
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
        skillsDB = makeSkills(),
        bagsDB = bagsDB,
        now = NOW,
        difficulty = difficulty,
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

local function linesOfKind(out, kind)
    local found = {}
    for _, line in ipairs(out.lines) do
        if line.kind == kind then
            found[#found + 1] = line
        end
    end
    return found
end

-- True when some note line carries the exact text.
local function hasNote(out, text)
    for _, line in ipairs(linesOfKind(out, "note")) do
        if line.left == text then
            return true
        end
    end
    return false
end

-- The rows after the Worth making heading, since can make and buy
-- rows above it are row lines too.
local function worthRows(out)
    local rows = {}
    local at
    for i, line in ipairs(out.lines) do
        if line.kind == "heading" and line.left == "Worth making?" then
            at = i
        end
    end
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

-- Test 15: for an unlearned recipe the upgrade hint must be asked
tests.unlearned_upgrade_no_crafter = function(_, assert_eq)
    local seen = nil
    local recipe = baseRecipe()
    recipe.learned = false
    local out = Model(ctxFor({
        recipe = recipe,
        ext = {
            upgrade = function(itemID, crafter)
                seen = { itemID = itemID, crafter = crafter }
                return { slot = "Wrist", who = { { guid = OC, seen = NOW - 3600 } } }
            end,
        },
    }))
    assert_eq(type(out), "table", "a usable ctx builds a model")
    assert_eq(seen.itemID, 8050, "upgrade is asked about the recipe output")
    assert_eq(seen.crafter, nil, "an unlearned recipe passes no crafter")
    assert_eq(#worthRows(out), 1, "the upgrade answer still earns its row")
end

-- Test 16: a minimal saved record with only a name, the learned flag
-- and an output must degrade quietly, and the missing reagent list
-- picks the note that fits the learned flag.
tests.old_record_degrades = function(_, assert_eq)
    local learned = Model(ctxFor({
        recipe = { name = "Bronze Mace", learned = true, out = 8050 },
    }))
    assert_eq(type(learned), "table", "a minimal learned record still builds")
    assert_eq(learned.sub, "Learned", "no diff word reads as plain Learned")
    assert_eq(#learned.lines, 1, "the degraded recipe shows a single line")
    assert_eq(learned.lines[1].kind, "note", "the only line is a note")
    assert_eq(learned.lines[1].left, ProfFormat.Grey("Reagents not recorded yet."),
        "a learned recipe without reagents says so in grey")
    local unlearned = Model(ctxFor({
        recipe = { name = "Bronze Mace", out = 8050 },
    }))
    assert_eq(type(unlearned), "table", "a minimal unlearned record still builds")
    assert_eq(unlearned.lines[1].left, ProfFormat.Grey(
        "Materials are not recorded yet. Open this profession once on "
        .. "this character to record them."),
        "an unlearned recipe without reagents tells how to record them")
end

-- Test 17: a reagent name the api has not cached marks the whole model
-- pending, and a missing api icon falls back to the saved icon.
tests.uncached_name_pending = function(_, assert_eq)
    local recipe = baseRecipe()
    recipe.icon = 4321
    local out = Model(ctxFor({
        recipe = recipe,
        api = {
            ItemName = function() return nil end,
            ItemIcon = function() return nil end,
        },
    }))
    assert_eq(type(out), "table", "a usable ctx builds a model")
    assert_eq(out.pending, true, "an unknown reagent name marks the model pending")
    assert_eq(out.icon, 4321, "a missing api icon falls back to the saved one")
end

-- Test 18: without the bag addon there is no can make section and the
-- materials block closes with the install note, while the model still
-- answers.
tests.no_bags_db = function(_, assert_eq)
    local out = Model(ctxFor({ bagsDB = false, index = false, memo = false }))
    assert_eq(type(out), "table", "a missing bag addon still builds a model")
    local foundCanMake = false
    for _, heading in ipairs(linesOfKind(out, "heading")) do
        if heading.left == "Can make" then
            foundCanMake = true
        end
    end
    assert_eq(foundCanMake, false, "no stock index gives no can make section")
    local last = out.lines[#out.lines]
    assert_eq(last.kind, "note", "the install note closes the list")
    assert_eq(last.left,
        ProfFormat.Grey("Install Mehlo Bags to see who has the materials."),
        "the last line tells the viewer to install Mehlo Bags")
end

-- Test 19: the makers wiring must find the viewed character's own sub
-- recipe through the knowers index, count the crafts it allows from
-- the memo, and name the other characters who also know the item.
tests.makers_wiring = function(_, assert_eq)
    local ctx = ctxFor({
        recipe = {
            name = "Bronze Mace", out = 8050, learned = true, diff = 3,
            r = { { id = 3466, qty = 1 } },
        },
        holdings = { [OC] = { bags = { item(2838, 6) } } },
    })
    -- Two characters know a recipe that crafts the Tin Bar: the
    -- viewer, whose own version smelts two ore per bar, and Od, who
    -- only needs to be listed as another knower.
    local db = ctx.skillsDB
    db.characters[OC].professions = { Blacksmithing = { recipes = {
        { learned = true, recipeID = 11, out = 3466,
            r = { { id = 2838, qty = 2 } }, makes = 1 },
    } } }
    db.characters[OD].professions = { Blacksmithing = { recipes = {
        { learned = true, recipeID = 12, out = 3466 },
    } } }
    local out = Model(ctx)
    assert_eq(type(out), "table", "a usable ctx builds a model")
    local note = "You can make 3 more from your bags. So can " .. ProfFormat.Who(ctx, OD)
    assert_eq(hasNote(out, note), true,
        "six ore make three spare bars, credited to Od too")
end

-- Test 20: damaged inputs of every shape must answer nil or a table
-- and never raise, so a broken save cannot break the pane.
tests.damaged_inputs = function(_, assert_eq)
    -- The name rule is exact: a recipe whose name is not a string
    -- answers nil, everything else may degrade to nil or a table.
    local named = Model(ctxFor({
        recipe = { name = 5, learned = true, out = 8050 },
    }))
    assert_eq(named, nil, "a recipe without a string name answers nil")
    local cases = {
        { label = "profession text", overrides = { profession = "x" } },
        { label = "skills text", overrides = { skillsDB = "x" } },
        { label = "bags text", overrides = { bagsDB = "x" } },
    }
    for i, plan in ipairs(cases) do
        local ok, out = pcall(Model, ctxFor(plan.overrides))
        assert_eq(ok, true, "case " .. i .. " (" .. plan.label .. ") never throws")
        assert_eq(out == nil or type(out) == "table", true,
            "case " .. i .. " answers nil or a table")
    end
    -- Nil and string recipes, and a nil ctx, go straight to Model.
    local bare = { { label = "no ctx", args = nil },
        { label = "no recipe", args = {} },
        { label = "recipe text", args = { recipe = "Bronze Mace" } } }
    for i, plan in ipairs(bare) do
        local ok, out = pcall(Model, plan.args)
        assert_eq(ok, true, "bare case " .. i .. " (" .. plan.label .. ") never throws")
        assert_eq(out == nil or type(out) == "table", true,
            "bare case " .. i .. " answers nil or a table")
    end
end

return tests