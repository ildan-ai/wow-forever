local ns = ...

-- The whole recipe detail model: the sub line, the can make rows from
-- stock, the materials block, and the worth making rows. ProfPane.lua
-- does not exist yet, so every test in this file fails until it lands.

-- Real modules load beside the new one so expected strings are built
-- with ProfFormat and the stock counts come from the real index code,
-- never from a stub that could drift from the game.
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

-- Fixture: five characters of one household. Oc is both the viewed and
-- the logged-in character in every test.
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
    skillsDB.characters[guid] = {
        name = spec.name, surname = spec.surname, class = spec.class,
    }
end

-- Names come from the api stub, so any stable id works here.
local NAMES = { [2841] = "Bronze Bar", [8050] = "Bronze Mace" }

local function item(itemID, count)
    return { itemID = itemID, count = count }
end

-- A saved bag record in the shape the index reads. The bag list is only
-- written when the test gives one, because an empty list still counts
-- as a scan: leaving the key out is how a record says never scanned.
local function recordFor(guid, spec)
    local record = {
        bankItems = spec.bank or {},
        mailItems = {},
        lastSeen = spec.lastSeen or (NOW - 3600),
    }
    if spec.bags then
        record.bagItems = spec.bags
    end
    -- Bank proof is the default, so tests opt out with bankSeen false.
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

-- Every guid joins the bag database, so Recorded sees the whole
-- household; a test only overrides the holdings it cares about.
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

-- The difficulty stub stands in for the UI's UI.RecipeDifficulty: it
-- only knows the four saved diff values the pane can store.
local function difficulty(diff)
    if diff == 3 then
        return "Grey", "808080"
    end
    if diff == 2 then
        return "Yellow", "ffff00"
    end
    return "Orange", "ff8040"
end

-- The default recipe under test: a learned smithing item that takes
-- five Bronze Bars, so bag and bank counts turn into whole crafts.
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
-- per test overrides copied on top. holdings shapes the bag database.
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
        -- One line per stub keeps the ctx block short to read.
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

tests.sub_orange_with_needs = function(_, assert_eq)
    local recipe = baseRecipe()
    recipe.diff = 1
    recipe.trivial = 155
    recipe.needs = {
        { type = 0, name = "Anvil" },
        { type = 1, name = "Blacksmith Hammer" },
    }
    local out = Model(ctxFor({ recipe = recipe }))
    assert_eq(type(out), "table", "a usable ctx builds a model")
    assert_eq(out.name, "Bronze Mace", "the name comes from the recipe")
    assert_eq(out.icon, 133000 + 8050, "the icon comes from the api")
    assert_eq(out.itemID, 8050, "the item id is the recipe output")
    assert_eq(out.learned, true, "the learned flag is copied")
    local sub = ProfFormat.Paint("ff8040", "Orange") .. ", grey at 155"
        .. ProfFormat.Grey(" · ") .. "Anvil, Blacksmith Hammer"
    assert_eq(out.sub, sub, "the sub paints the word then the grey point and needs")
end

tests.sub_grey_no_gain_makes = function(_, assert_eq)
    local recipe = baseRecipe()
    recipe.diff = 1
    recipe.trivial = 150
    recipe.makes = 2
    recipe.needs = { { type = 0, name = "Forge" } }
    local out = Model(ctxFor({
        recipe = recipe,
        profession = { skill = 200, max = 300, skillAtScan = 200, recipes = {} },
    }))
    assert_eq(type(out), "table", "a usable ctx builds a model")
    local sub = ProfFormat.Paint("808080", "Grey") .. ", no skill gain"
        .. ProfFormat.Grey(" · ") .. "Forge"
        .. ProfFormat.Grey(" · ") .. "Makes 2"
    assert_eq(out.sub, sub, "a grey recipe names no gain, then needs, then makes")
end

tests.sub_unlearned_red = function(_, assert_eq)
    local recipe = baseRecipe()
    recipe.learned = false
    recipe.diff = 3
    recipe.trivial = 140
    recipe.needs = { { type = 0, name = "Forge" } }
    local out = Model(ctxFor({ recipe = recipe }))
    assert_eq(type(out), "table", "a usable ctx builds a model")
    assert_eq(out.learned, false, "the learned flag is copied")
    local sub = ProfFormat.Red("Not learned") .. ", grey at 140"
        .. ProfFormat.Grey(" · ") .. "Forge"
    assert_eq(out.sub, sub, "an unlearned recipe stays red with a grey point")
    -- The saved diff was recorded from someone else's skill, so no
    -- difficulty word may color the sub at all.
    for _, banned in ipairs({ "Orange", "Yellow", "Grey" }) do
        assert_eq(string.find(out.sub, banned, 1, true), nil,
            "no colored " .. banned .. " word appears")
    end
end

tests.sub_stale_when_last_opened = function(_, assert_eq)
    local recipe = baseRecipe()
    recipe.diff = 2
    local out = Model(ctxFor({
        recipe = recipe,
        profession = { skill = 100, max = 300, skillAtScan = 90, recipes = {} },
    }))
    assert_eq(type(out), "table", "a usable ctx builds a model")
    assert_eq(out.sub,
        ProfFormat.Paint("ffff00", "Yellow") .. ProfFormat.Grey(" when last opened"),
        "a moved skill marks the word as read when last opened")
end

tests.can_make_rows = function(_, assert_eq)
    local out = Model(ctxFor({
        holdings = {
            [OC] = { bags = { item(2841, 14) }, bank = { item(2841, 1) } },
        },
    }))
    assert_eq(type(out), "table", "a usable ctx builds a model")
    local rows = linesOfKind(out, "row")
    assert_eq(#rows, 2, "two can make rows, no all characters row")
    assert_eq(rows[1].left, "From your bags", "the first row counts bags")
    assert_eq(rows[1].right, "2", "fourteen bars make two crafts of five")
    assert_eq(rows[2].left, "With your bank and mail too", "the second row adds bank and mail")
    assert_eq(rows[2].right, "3", "fifteen own bars make three crafts")
    local headings = linesOfKind(out, "heading")
    assert_eq(#headings, 2, "a can make heading and a materials heading")
    assert_eq(headings[1].left, "Can make", "the can make section opens the list")
    assert_eq(headings[2].left, "Materials for 1", "the materials heading follows the rows")
    -- Every heading carries a gap except the very first line of the list.
    assert_eq(headings[1].gap, nil, "the first heading opens the list without a gap")
    assert_eq(headings[2].gap, true, "a later heading carries a gap")
end

tests.can_make_all_row = function(_, assert_eq)
    local out = Model(ctxFor({
        holdings = {
            [OC] = { bags = { item(2841, 14) }, bank = { item(2841, 1) } },
            [OD] = { bags = { item(2841, 6) } },
        },
    }))
    assert_eq(type(out), "table", "a usable ctx builds a model")
    local rows = linesOfKind(out, "row")
    assert_eq(#rows, 3, "three can make rows with the all characters row")
    assert_eq(rows[3].left, "With all characters", "the third row counts everyone")
    assert_eq(rows[3].right, "4", "twenty one bars make four crafts")
end

tests.bank_unrecorded_never_zero = function(_, assert_eq)
    local out = Model(ctxFor({
        holdings = {
            [OC] = { bags = { item(2841, 14) }, bankSeen = false },
        },
    }))
    assert_eq(type(out), "table", "a usable ctx builds a model")
    local rows = linesOfKind(out, "row")
    assert_eq(#rows, 2, "an unknown bank still leaves two rows")
    assert_eq(rows[1].right, "2", "the bags row keeps its count")
    assert_eq(rows[2].right, ProfFormat.Grey("bank not recorded yet"),
        "an unrecorded bank reads as unknown, never as zero")
end

tests.bags_unrecorded = function(_, assert_eq)
    -- Case one: only the bags were never scanned, the bank was.
    local outOne = Model(ctxFor({
        holdings = { [OC] = { bank = { item(2841, 1) } } },
    }))
    assert_eq(type(outOne), "table", "a usable ctx builds a model")
    local rowsOne = linesOfKind(outOne, "row")
    assert_eq(#rowsOne, 2, "unknown bags still leave two rows")
    assert_eq(rowsOne[1].right, ProfFormat.Grey("bags not recorded yet"),
        "an unrecorded bag list reads as unknown")
    assert_eq(rowsOne[2].right, ProfFormat.Grey("bags not recorded yet"),
        "the second row names bags too")

    -- Case two: the bank is also unrecorded, so both places are named.
    local outTwo = Model(ctxFor({
        holdings = { [OC] = { bank = { item(2841, 1) }, bankSeen = false } },
    }))
    assert_eq(type(outTwo), "table", "a usable ctx builds a model")
    local rowsTwo = linesOfKind(outTwo, "row")
    assert_eq(#rowsTwo, 2, "unknown bags and bank still leave two rows")
    assert_eq(rowsTwo[1].right, ProfFormat.Grey("bags not recorded yet"),
        "the first row still names the bags")
    assert_eq(rowsTwo[2].right, ProfFormat.Grey("bags and bank not recorded yet"),
        "the second row names both unrecorded places")
end

tests.unlearned_no_can_make = function(_, assert_eq)
    local recipe = baseRecipe()
    recipe.learned = false
    local out = Model(ctxFor({
        recipe = recipe,
        holdings = { [OC] = { bags = { item(2841, 14) } } },
    }))
    assert_eq(type(out), "table", "a usable ctx builds a model")
    local foundCanMake = false
    local foundMaterials = false
    for _, heading in ipairs(linesOfKind(out, "heading")) do
        if heading.left == "Can make" then
            foundCanMake = true
        end
        if heading.left == "Materials for 1" then
            foundMaterials = true
        end
    end
    assert_eq(foundCanMake, false, "an unlearned recipe has no can make section")
    assert_eq(foundMaterials, true, "an unlearned recipe still lists materials")
end

return tests
