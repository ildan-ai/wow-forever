local ns = ...

-- The reagent panel for a recipe: one material line per merged reagent,
-- holder lines from the stock index, maker and buy hints, and the short
-- summary. ProfMaterials.lua does not exist yet, so every test in this
-- file fails until that module lands.

-- Real Stock and ProfFormat load beside the new module so expected
-- strings are built with ProfFormat and never hard-code escapes.
local ns2 = {}
for _, file in ipairs({ "Stock.lua", "ProfFormat.lua", "ProfMaterials.lua" }) do
    local chunk = loadfile("MehloSkills/" .. file)
    assert(chunk, "cannot load MehloSkills/" .. file)
    chunk("MehloSkills", ns2)
end
assert(type(ns2.ProfMaterials) == "table", "ProfMaterials.lua did not define ns.ProfMaterials")

local Stock = ns2.Stock
local ProfFormat = ns2.ProfFormat
local ProfMaterials = ns2.ProfMaterials

local tests = {}

-- Fixture: five characters of one household. Oc is both the viewed and
-- the logged-in character in every test.
local NOW = 1000000
local OC = "Player-6925-0000000A"
local OD = "Player-6925-0000000B"
local ON = "Player-6925-0000000C"
local OS = "Player-6925-0000000D"
local OT = "Player-6925-0000000E"

local CHAR = {
    [OC] = { name = "Mehl", surname = "Oc", class = "WARRIOR" },
    [OD] = { name = "Mehl", surname = "Od", class = "PALADIN" },
    [ON] = { name = "Mehl", surname = "On", class = "HUNTER" },
    [OS] = { name = "Mehl", surname = "Os", class = "MAGE" },
    [OT] = { name = "Mehl", surname = "Ot", class = "PRIEST" },
}

local skillsDB = { characters = {} }
for guid, spec in pairs(CHAR) do
    skillsDB.characters[guid] = {
        name = spec.name,
        surname = spec.surname,
        class = spec.class,
    }
end

-- Names come from the api stub, so any stable id works here.
local NAMES = {
    [2841] = "Bronze Bar",
    [1210] = "Shadowgem",
    [3466] = "Tin Bar",
    [3477] = "Coarse Grinding Stone",
}

local function item(itemID, count)
    return { itemID = itemID, count = count }
end

-- A saved bag record in the shape the index reads: flat lists, a bag
-- scan stamp, and bank proof so every bank counts as recorded.
local function recordFor(guid, spec)
    local record = {
        bagItems = spec.bags or {},
        bankItems = spec.bank or {},
        mailItems = {},
        lastSeen = spec.lastSeen or (NOW - 3600),
        bankSeen = true,
        bankScannedAt = spec.bankScannedAt or (NOW - 7200),
    }
    -- The class rides on the bag record too, as the fixture promises.
    for key, value in pairs(CHAR[guid]) do
        record[key] = value
    end
    return record
end

-- Every guid joins every database, so Guids and Recorded see the whole
-- household; a test only overrides the holdings it cares about.
local function allChars(holdings)
    local specs = { [OC] = {}, [OD] = {}, [ON] = {}, [OS] = {}, [OT] = {} }
    for guid, extra in pairs(holdings or {}) do
        for key, value in pairs(extra) do
            specs[guid][key] = value
        end
    end
    return specs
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
        recipe = { r = {} },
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

-- True when some note line carries the exact text, so maker notes can
-- be checked without pinning their position among the other notes.
local function hasNote(out, text)
    for _, line in ipairs(linesOfKind(out, "note")) do
        if line.left == text then
            return true
        end
    end
    return false
end

tests.one_holder_with_bank_age = function(_, assert_eq)
    local ctx = ctxFor({
        holdings = {
            [OC] = {
                bags = { item(2841, 14) },
                bank = { item(2841, 1) },
                bankScannedAt = NOW - 82800,
            },
        },
        recipe = { r = { { id = 2841, qty = 5 } } },
    })
    local out = ProfMaterials.Build(ctx)
    assert_eq(type(out), "table", "a usable ctx builds a result")
    assert_eq(#out.lines, 2, "one material line and one holder line")
    local mat = out.lines[1]
    assert_eq(mat.kind, "material", "the first line is the material")
    assert_eq(mat.left, "Bronze Bar", "the name comes from the api")
    assert_eq(mat.right, "need 5", "enough stock reads as plain need")
    assert_eq(mat.icon, 133000 + 2841, "the icon comes from the api")
    assert_eq(mat.itemID, 2841, "the material carries its item id")
    assert_eq(mat.gap, nil, "the first material line has no gap")
    local holder = out.lines[2]
    local left = ProfFormat.Who(ctx, OC, " (you)")
    local right = "15 (bags 14, bank 1 "
        .. ProfFormat.Grey(ProfFormat.Age(NOW, NOW - 82800)) .. ")"
    assert_eq(holder.kind, "holder", "the second line is the holder")
    assert_eq(holder.left, left, "the viewed character reads with a you suffix")
    assert_eq(holder.right, right, "the right lists places and each place age")
    assert_eq(#linesOfKind(out, "holder"), 1, "a single holder gets no Total line")
    assert_eq(out.others, false, "only the viewed character holds copies")
    assert_eq(#out.short, 0, "nothing is short")
end

tests.five_holders_total_line = function(_, assert_eq)
    local ctx = ctxFor({
        holdings = {
            [OC] = { bags = { item(1210, 2) } },
            [OD] = { bags = { item(1210, 3) }, lastSeen = NOW - 3600 },
            [ON] = { bank = { item(1210, 3) } },
            [OS] = { bags = { item(1210, 1) } },
            [OT] = { bags = { item(1210, 2) } },
        },
        recipe = { r = { { id = 1210, qty = 1 } } },
    })
    local out = ProfMaterials.Build(ctx)
    local holders = linesOfKind(out, "holder")
    assert_eq(#holders, 6, "five holders plus the Total line")
    -- The viewed character comes first, the rest follow by name.
    assert_eq(holders[1].left, ProfFormat.Who(ctx, OC, " (you)"), "the viewed character sorts first")
    assert_eq(holders[1].right, "2 (bags 2)", "the logged-in bags carry no age")
    assert_eq(holders[2].left, ProfFormat.Who(ctx, OD, ""), "the second holder is Od")
    local odRight = "3 (bags 3 " .. ProfFormat.Grey(ProfFormat.Age(NOW, NOW - 3600)) .. ")"
    assert_eq(holders[2].right, odRight, "another character's bags carry their age")
    assert_eq(holders[3].left, ProfFormat.Who(ctx, ON, ""), "the third holder is On")
    assert_eq(holders[4].left, ProfFormat.Who(ctx, OS, ""), "the fourth holder is Os")
    assert_eq(holders[5].left, ProfFormat.Who(ctx, OT, ""), "the fifth holder is Ot")
    assert_eq(holders[6].kind, "holder", "the Total line is still a holder line")
    assert_eq(holders[6].left, "Total", "the summed line is named Total")
    assert_eq(holders[6].right, "11", "the Total sums every holder line")
    assert_eq(out.others, true, "other characters hold copies")
    assert_eq(#out.short, 0, "eleven copies cover a need of one")
end

tests.short_shows_red_and_none = function(_, assert_eq)
    local ctx = ctxFor({
        recipe = { r = { { id = 3466, qty = 1 } } },
    })
    local out = ProfMaterials.Build(ctx)
    assert_eq(#out.lines, 2, "a material line and the none note")
    assert_eq(out.lines[1].right, ProfFormat.Red("need 1, short 1"), "a shortfall paints the need red")
    assert_eq(out.lines[2].kind, "note", "no holders means a note line")
    assert_eq(out.lines[2].left, ProfFormat.Grey("None on any character"), "the note says nobody holds it")
    assert_eq(#out.short, 1, "the shortfall lands in short")
    local entry = out.short[1]
    assert_eq(entry.id, 3466, "short names the item")
    assert_eq(entry.need, 1, "short carries the need")
    assert_eq(entry.have, 0, "short carries the have")
    assert_eq(entry.short, 1, "short carries the gap")
end

tests.maker_notes_when_short = function(_, assert_eq)
    -- Case one: the viewer knows the recipe but crafts none spare.
    local ctxOne = ctxFor({
        recipe = { r = { { id = 3466, qty = 1 } } },
        makers = function() return { viewerKnows = true, viewerCrafts = 0, others = { OD, OT } } end,
    })
    local outOne = ProfMaterials.Build(ctxOne)
    local textOne = "You can make it. So can "
        .. ProfFormat.Join({ ProfFormat.Who(ctxOne, OD), ProfFormat.Who(ctxOne, OT) })
    assert_eq(hasNote(outOne, textOne), true, "a zero craft count still names the viewer a maker")

    -- Case two: spare crafts count into the text, others appended.
    local ctxTwo = ctxFor({
        recipe = { r = { { id = 3466, qty = 1 } } },
        makers = function() return { viewerKnows = true, viewerCrafts = 3, others = { OD } } end,
    })
    local outTwo = ProfMaterials.Build(ctxTwo)
    local textTwo = "You can make 3 more from your bags. So can "
        .. ProfFormat.Join({ ProfFormat.Who(ctxTwo, OD) })
    assert_eq(hasNote(outTwo, textTwo), true, "spare crafts name the count and the others")

    -- Case three: a viewer who cannot craft it, but someone else can.
    local ctxThree = ctxFor({
        recipe = { r = { { id = 3466, qty = 1 } } },
        makers = function() return { viewerKnows = false, viewerCrafts = nil, others = { OD } } end,
    })
    local outThree = ProfMaterials.Build(ctxThree)
    local textThree = ProfFormat.Join({ ProfFormat.Who(ctxThree, OD) }) .. " can make it"
    assert_eq(hasNote(outThree, textThree), true, "an unknowing viewer credits the other maker")
end

tests.maker_line_when_bank_covers = function(_, assert_eq)
    local ctx = ctxFor({
        holdings = { [OC] = { bank = { item(3477, 2) } } },
        recipe = { r = { { id = 3477, qty = 2 } } },
        makers = function() return { viewerKnows = true, viewerCrafts = 3, others = {} } end,
    })
    local out = ProfMaterials.Build(ctx)
    local mat = out.lines[1]
    assert_eq(mat.right, "need 2", "bank copies cover the need, so no red text")
    assert_eq(hasNote(out, "You can make 3 more from your bags"), true,
        "empty bags with bank stock hint at crafting more")
end

tests.no_maker_note_when_bags_cover = function(_, assert_eq)
    local ctx = ctxFor({
        holdings = { [OC] = { bags = { item(3477, 5) } } },
        recipe = { r = { { id = 3477, qty = 2 } } },
        makers = function() return { viewerKnows = true, viewerCrafts = 3, others = {} } end,
    })
    local out = ProfMaterials.Build(ctx)
    assert_eq(#linesOfKind(out, "note"), 0, "bags covering the need give no maker note")
    assert_eq(#out.short, 0, "five copies cover a need of two")
end

-- Buy lines sit with the holder lines, indented under their material.
local function buyLines(out)
    local found = {}
    for _, line in ipairs(linesOfKind(out, "holder")) do
        if line.left:find("^Buy ") then
            found[#found + 1] = line
        end
    end
    return found
end

tests.buy_line_row_when_short = function(_, assert_eq)
    -- Case one: a single missing copy prices as Buy it.
    local ctxOne = ctxFor({
        recipe = { r = { { id = 3466, qty = 1 } } },
        ext = { buy = function() return { unit = 256, seen = NOW - 86400 } end },
    })
    local outOne = ProfMaterials.Build(ctxOne)
    local rowsOne = buyLines(outOne)
    assert_eq(#rowsOne, 1, "a priced shortfall shows one buy line under its material")
    assert_eq(rowsOne[1].left, "Buy it " .. ProfFormat.Grey("(1d ago)"),
        "the buy left names one copy and its age")
    assert_eq(rowsOne[1].right, ProfFormat.Money(256), "the buy right prices the missing copies")

    -- Case two: several missing copies name the count in the left.
    local ctxTwo = ctxFor({
        recipe = { r = { { id = 3466, qty = 3 } } },
        ext = { buy = function() return { unit = 100, seen = NOW - 86400 } end },
    })
    local outTwo = ProfMaterials.Build(ctxTwo)
    local rowsTwo = buyLines(outTwo)
    assert_eq(#rowsTwo, 1, "a larger shortfall still shows one buy line under its material")
    assert_eq(string.sub(rowsTwo[1].left, 1, 6), "Buy 3 ", "a multi copy buy names the count")
    assert_eq(rowsTwo[1].right, ProfFormat.Money(300), "three copies price as three units")

    -- Case three to five: no usable price means no row at all.
    local plans = {
        { label = "nil", unit = nil },
        { label = "zero", unit = 0 },
        { label = "text", unit = "cheap" },
    }
    for i, plan in ipairs(plans) do
        local ctx = ctxFor({
            recipe = { r = { { id = 3466, qty = 1 } } },
            ext = { buy = function() return { unit = plan.unit, seen = NOW } end },
        })
        local out = ProfMaterials.Build(ctx)
        assert_eq(#linesOfKind(out, "row"), 0, "case " .. i .. " (" .. plan.label .. ") shows no buy row")
    end
end

return tests
