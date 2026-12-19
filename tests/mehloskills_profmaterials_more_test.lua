local ns = ...

-- ProfMaterials.Build, part two of two (tests 8 to 19; tests 1 to 7
-- live in another file). Real Stock and ProfFormat load next to the
-- module under test, so the fixture builds a real index and lets Build
-- make its own memo. ProfMaterials.lua does not exist yet, so every
-- test fails until it lands.

-- One fresh ns2 per test, so no state leaks between tests.
local function loadAll()
    local ns2 = {}
    for _, file in ipairs({ "Stock.lua", "ProfFormat.lua", "ProfMaterials.lua" }) do
        local chunk = loadfile("MehloSkills/" .. file)
        assert(chunk, "cannot load MehloSkills/" .. file)
        chunk("MehloSkills", ns2)
    end
    assert(type(ns2.ProfMaterials) == "table", "ProfMaterials.lua did not define ns.ProfMaterials")
    return ns2
end

-- Five guids named Mehl with one letter surnames, so display name
-- order matches guid order; Oc is the default viewed and logged in one.
local GUIDS = {
    "Player-6925-0000000A", "Player-6925-0000000B", "Player-6925-0000000C",
    "Player-6925-0000000D", "Player-6925-0000000E",
}
local SURNAMES = { "Oc", "Od", "On", "Os", "Ot" }
local CLASSES = { "WARRIOR", "PALADIN", "HUNTER", "MAGE", "PRIEST" }
local NOW = 1000000

-- The reagent item the default context asks about, with its name and icon.
local ITEM = 2841
local NAMES = { [ITEM] = "Copper Ore" }
local ICONS = { [ITEM] = 12345 }

-- A bag record with every place present and empty; the bank is
-- recorded by default, so a test strips only what it needs.
local function baseRecord()
    return {
        bagItems = {}, bankItems = {}, mailItems = {},
        lastSeen = 999900, bankSeen = true, bankScannedAt = 999800,
    }
end

-- Default context: Oc holds one Copper Ore, the recipe needs two, so
-- one copy is short. The setup hook mutates records before the index
-- is built; every other override replaces one ctx field afterwards.
local function ctxFor(ns2, overrides)
    overrides = overrides or {}
    local skillsDB, bagsDB, recs = { characters = {} }, { characters = {} }, {}
    for i, guid in ipairs(GUIDS) do
        skillsDB.characters[guid] = {
            name = "Mehl", surname = SURNAMES[i], class = CLASSES[i],
        }
        recs[guid] = baseRecord()
    end
    recs[GUIDS[1]].bagItems = { { itemID = ITEM, count = 1 } }
    if overrides.setup then overrides.setup(recs) end
    for _, guid in ipairs(GUIDS) do bagsDB.characters[guid] = recs[guid] end
    local ctx = {
        recipe = { r = { { id = ITEM, qty = 2 } } },
        guid = GUIDS[1], loggedGuid = GUIDS[1],
        skillsDB = skillsDB, bagsDB = bagsDB, now = NOW,
        -- Build makes its own memo because ctx.memo stays nil.
        api = { ItemName = function(id) return NAMES[id] end,
            ItemIcon = function(id) return ICONS[id] end },
        ext = { buy = function() return nil end },
        index = ns2.Stock.Build(bagsDB),
    }
    for key, value in pairs(overrides) do
        if key ~= "setup" then
            if value == false then ctx[key] = nil else ctx[key] = value end
        end
    end
    return ctx
end

local function countKind(lines, kind)
    local n = 0
    for _, line in ipairs(lines) do
        if line.kind == kind then n = n + 1 end
    end
    return n
end

local function noLeftOf(lines, kind, left)
    for _, line in ipairs(lines) do
        if line.kind == kind and line.left == left then return false end
    end
    return true
end

local function forgetBank(rec)
    rec.bankSeen, rec.bankScannedAt, rec.bankItems = nil, nil, {}
end

local tests = {}

-- 8. One unrecorded bank: the two one character note lines close it.
function tests.bank_not_recorded_one(_, assert_eq)
    local ns2 = loadAll()
    local PM, F = ns2.ProfMaterials, ns2.ProfFormat
    local ot = GUIDS[5]
    local ctx = ctxFor(ns2, { setup = function(recs) forgetBank(recs[ot]) end })
    local out = PM.Build(ctx)
    assert_eq(#out.lines, 4, "material, holder and two notes")
    assert_eq(out.lines[3].left, F.Who(ctx, ot) .. F.Grey("'s bank: not recorded yet."),
        "the first note names the unrecorded bank")
    assert_eq(out.lines[4].left,
        F.Grey("Open the bank on " .. F.NameOf(ctx, ot) .. " to record it."),
        "the second note says to open that bank")
end

-- 9. Two unrecorded banks: the several form lists both painted names.
function tests.bank_not_recorded_many(_, assert_eq)
    local ns2 = loadAll()
    local PM, F = ns2.ProfMaterials, ns2.ProfFormat
    local stripped = { GUIDS[4], GUIDS[5] }
    local ctx = ctxFor(ns2, { setup = function(recs)
        for _, guid in ipairs(stripped) do forgetBank(recs[guid]) end
    end })
    local out = PM.Build(ctx)
    local names = {}
    for _, guid in ipairs(stripped) do
        names[#names + 1] = F.Who(ctx, guid)
    end
    assert_eq(out.lines[3].left,
        F.Grey("Banks not recorded yet: ") .. F.Join(names) .. F.Grey("."),
        "the several note lists both names")
    assert_eq(out.lines[4].left,
        F.Grey("Open the bank on each one to record it."),
        "the second note asks for every bank")
end

-- 10. With no reagent short, no bank note appears at all.
function tests.no_bank_note_when_not_short(_, assert_eq)
    local ns2 = loadAll()
    local PM = ns2.ProfMaterials
    local ctx = ctxFor(ns2, { setup = function(recs)
        recs[GUIDS[1]].bagItems = { { itemID = ITEM, count = 2 } }
    end })
    local out = PM.Build(ctx)
    assert_eq(countKind(out.lines, "note"), 0, "no notes when not short")
    assert_eq(#out.short, 0, "nothing is short")
end

-- 11. A missing or crashing ItemName falls back to the placeholder.
function tests.unknown_name_pending(_, assert_eq)
    local ns2 = loadAll()
    local PM = ns2.ProfMaterials
    local api = { ItemName = function() return nil end, ItemIcon = function() return nil end }
    local out = PM.Build(ctxFor(ns2, { api = api }))
    assert_eq(out.lines[1].left, "Item " .. ITEM, "the placeholder name")
    assert_eq(out.pending, true, "a missing name marks pending")
    -- The pcall is the assertion: Build must catch the name lookup.
    local api2 = { ItemName = function() error("item db gone") end, ItemIcon = function() return nil end }
    local ok, out2 = pcall(PM.Build, ctxFor(ns2, { api = api2 }))
    assert_eq(ok, true, "a throwing ItemName must not escape Build")
    assert_eq(out2.lines[1].left, "Item " .. ITEM, "the throw reads as not found")
    assert_eq(out2.pending, true, "the throw also marks pending")
end

-- 12. No index: plain needs, no holders, the install note, noBags set.
function tests.no_bags_index(_, assert_eq)
    local ns2 = loadAll()
    local PM, F = ns2.ProfMaterials, ns2.ProfFormat
    local out = PM.Build(ctxFor(ns2, { index = false }))
    assert_eq(countKind(out.lines, "material"), 1, "one material line")
    assert_eq(countKind(out.lines, "holder"), 0, "no holder lines")
    assert_eq(out.lines[1].right, "need 2", "the need is plain, never short")
    assert_eq(out.lines[2].kind, "note", "the last line is a note")
    assert_eq(out.lines[2].left,
        F.Grey("Install Mehlo Bags to see who has the materials."),
        "the install note closes the output")
    assert_eq(out.noBags, true, "noBags is set")
    assert_eq(#out.short, 0, "short stays empty without an index")
end

-- 13. Same id twice: one material line with the summed quantity.
function tests.duplicate_reagents_merge(_, assert_eq)
    local ns2 = loadAll()
    local PM = ns2.ProfMaterials
    local ctx = ctxFor(ns2, {
        recipe = { r = { { id = ITEM, qty = 2 }, { id = ITEM, qty = 3 } } },
        setup = function(recs)
            recs[GUIDS[1]].bagItems = { { itemID = ITEM, count = 5 } }
        end,
    })
    local out = PM.Build(ctx)
    assert_eq(countKind(out.lines, "material"), 1, "the id merged to one line")
    assert_eq(out.lines[1].right, "need 5", "the quantities summed")
end

-- 14. Damaged reagent lists and contexts answer nil, never throwing.
function tests.damaged_reagents_nil(_, assert_eq)
    local ns2 = loadAll()
    local PM = ns2.ProfMaterials
    local function badCtx(r)
        return ctxFor(ns2, { recipe = { r = r } })
    end
    -- Named fields, not positional: a nil ctx as a positional entry
    -- would break ipairs and silently skip its own case.
    local cases = {
        { label = "a zero qty", value = badCtx({ { id = ITEM, qty = 0 } }) },
        { label = "a string id", value = badCtx({ { id = "2841", qty = 1 } }) },
        { label = "an empty list", value = badCtx({}) },
        { label = "a nil list", value = badCtx(nil) },
        { label = "a nil ctx", value = nil },
        { label = "a ctx without recipe", value = { guid = GUIDS[1] } },
    }
    for _, case in ipairs(cases) do
        local ok, out = pcall(PM.Build, case.value)
        assert_eq(ok, true, case.label .. " does not throw")
        assert_eq(out, nil, case.label .. " answers nil")
    end
end

-- 15. Foreign bound copies drop out; the owner's own bound ones count.
function tests.bound_copies_dropped(_, assert_eq)
    local ns2 = loadAll()
    local PM, F = ns2.ProfMaterials, ns2.ProfFormat
    local od = GUIDS[2]
    local ctx = ctxFor(ns2, {
        recipe = { r = { { id = ITEM, qty = 5 } } },
        setup = function(recs)
            recs[GUIDS[1]].bagItems = { { itemID = ITEM, count = 2, isBound = true } }
            recs[od].bagItems = { { itemID = ITEM, count = 4, isBound = true } }
        end,
    })
    local out = PM.Build(ctx)
    assert_eq(countKind(out.lines, "holder"), 1, "only the owner holds usable copies")
    assert_eq(noLeftOf(out.lines, "holder", F.Who(ctx, od)), true, "Od has no holder line")
    assert_eq(out.lines[1].right, F.Red("need 5, short 3"),
        "the total excludes Od's bound copies but keeps Oc's")
    assert_eq(out.others, false, "no other character holds anything")
end

-- 16. A bank place whose scan stamp is missing reads as age unknown.
function tests.undated_bank_says_age_unknown(_, assert_eq)
    local ns2 = loadAll()
    local PM, F = ns2.ProfMaterials, ns2.ProfFormat
    local od = GUIDS[2]
    local ctx = ctxFor(ns2, {
        recipe = { r = { { id = ITEM, qty = 5 } } },
        setup = function(recs)
            recs[GUIDS[1]].bagItems = {}
            recs[od].bagItems = {}
            recs[od].bankItems = { { itemID = ITEM, count = 2 } }
            recs[od].bankScannedAt = nil
        end,
    })
    local out = PM.Build(ctx)
    assert_eq(countKind(out.lines, "holder"), 1, "Od alone holds the item")
    assert_eq(out.lines[2].right, "2 (bank 2 " .. F.Grey("age unknown") .. ")",
        "the stampless bank reads as age unknown")
end

-- 17. Viewing another character: viewed first without a you mark but
-- with a bag age; the logged in one carries the you mark, no age.
function tests.viewer_not_logged_in(_, assert_eq)
    local ns2 = loadAll()
    local PM, F = ns2.ProfMaterials, ns2.ProfFormat
    local od, oc = GUIDS[2], GUIDS[1]
    local ctx = ctxFor(ns2, {
        recipe = { r = { { id = ITEM, qty = 5 } } },
        guid = od, loggedGuid = oc,
        setup = function(recs)
            recs[oc].bagItems = { { itemID = ITEM, count = 3 } }
            recs[od].bagItems = { { itemID = ITEM, count = 3 } }
        end,
    })
    local out = PM.Build(ctx)
    assert_eq(out.lines[2].left, F.Who(ctx, od), "the viewed character leads")
    assert_eq(out.lines[2].right, "3 (bags 3 " .. F.Grey(F.Age(NOW, 999900)) .. ")",
        "the viewed bags still show an age")
    assert_eq(out.lines[3].left, F.Who(ctx, oc, " (you)"), "the you mark")
    assert_eq(out.lines[3].right, "3 (bags 3)", "own bags carry no age")
end

-- 18. Six reagents held by all five characters: exact line counts.
function tests.six_materials_five_holders(_, assert_eq)
    local ns2 = loadAll()
    local PM = ns2.ProfMaterials
    local ids = { 2841, 2842, 2843, 2844, 2845, 2846 }
    local recipe = { r = {} }
    for _, id in ipairs(ids) do
        recipe.r[#recipe.r + 1] = { id = id, qty = 1 }
        NAMES[id] = "Ore " .. id
    end
    local ctx = ctxFor(ns2, {
        recipe = recipe,
        setup = function(recs)
            for _, guid in ipairs(GUIDS) do
                local bags = {}
                for _, id in ipairs(ids) do
                    bags[#bags + 1] = { itemID = id, count = 1 }
                end
                recs[guid].bagItems = bags
            end
        end,
    })
    local out = PM.Build(ctx)
    assert_eq(out ~= nil, true, "Build answers for the full recipe")
    assert_eq(#out.lines, 42, "6 materials plus 6 times 6 holder lines")
    assert_eq(countKind(out.lines, "material"), 6, "one line per reagent")
    assert_eq(countKind(out.lines, "holder"), 36, "5 holders plus Total per reagent")
    assert_eq(countKind(out.lines, "note"), 0, "no notes when nothing is short")
    assert_eq(#out.short, 0, "nothing is short")
    assert_eq(out.others, true, "other characters hold the materials")
end

-- 19. Without a now stamp no holder line carries any age suffix.
function tests.now_missing_no_age(_, assert_eq)
    local ns2 = loadAll()
    local PM = ns2.ProfMaterials
    local od = GUIDS[2]
    local ctx = ctxFor(ns2, {
        recipe = { r = { { id = ITEM, qty = 5 } } },
        now = false,
        setup = function(recs)
            recs[od].bagItems = {}
            recs[od].bankItems = { { itemID = ITEM, count = 1 } }
        end,
    })
    local out = PM.Build(ctx)
    assert_eq(out.lines[2].right, "1 (bags 1)", "the viewed bags show no age")
    assert_eq(out.lines[3].right, "1 (bank 1)", "the undated bank shows no age")
end

-- 20. A missing bank anywhere hedges the none note: the item might sit
-- in a bank that was never scanned, so the wording must not claim it.
function tests.none_note_says_recorded_when_a_bank_is_missing(_, assert_eq)
    local ns2 = loadAll()
    local PM, F = ns2.ProfMaterials, ns2.ProfFormat
    local od = GUIDS[2]
    local ctx = ctxFor(ns2, { setup = function(recs)
        -- Empty bags so nobody holds the item, and Od's bank never
        -- scanned, so absence cannot be proven anywhere.
        recs[GUIDS[1]].bagItems = {}
        forgetBank(recs[od])
    end })
    local out = PM.Build(ctx)
    assert_eq(countKind(out.lines, "holder"), 0, "nobody holds the item")
    assert_eq(out.lines[2].kind, "note", "the none note still appears")
    assert_eq(out.lines[2].left,
        F.Grey("None recorded on any character"),
        "an unrecorded bank hedges the none note")
    -- Scanning that bank restores the plain wording: absence is proven.
    local scanned = ctxFor(ns2, { setup = function(recs2)
        recs2[GUIDS[1]].bagItems = {}
        forgetBank(recs2[od])
        recs2[od].bankSeen = true
        recs2[od].bankScannedAt = 999800
    end })
    local out2 = PM.Build(scanned)
    assert_eq(out2.lines[2].left,
        F.Grey("None on any character"),
        "a scanned bank restores the plain none note")
end

-- 21. When every character's bags and bank were recorded, the none note
-- keeps its plain wording.
function tests.none_note_plain_when_all_recorded(_, assert_eq)
    local ns2 = loadAll()
    local PM, F = ns2.ProfMaterials, ns2.ProfFormat
    -- The default fixture records bags and bank for all five; emptying
    -- the viewer's bags leaves no holders anywhere.
    local ctx = ctxFor(ns2, { setup = function(recs)
        recs[GUIDS[1]].bagItems = {}
    end })
    local out = PM.Build(ctx)
    assert_eq(countKind(out.lines, "holder"), 0, "nobody holds the item")
    assert_eq(out.lines[2].kind, "note", "the none note still appears")
    assert_eq(out.lines[2].left,
        F.Grey("None on any character"),
        "fully recorded stock keeps the plain none note")
end

-- 22. An index with no character data cannot prove absence either: the
-- none note hedges, because nothing was scanned for anyone.
function tests.none_note_says_recorded_when_no_characters(_, assert_eq)
    local ns2 = loadAll()
    local PM, F = ns2.ProfMaterials, ns2.ProfFormat
    -- An empty bagsDB builds an index whose guids list is empty, so
    -- Build sees a table index that knows no characters at all.
    local ctx = ctxFor(ns2, { index = ns2.Stock.Build({ characters = {} }) })
    local out = PM.Build(ctx)
    assert_eq(countKind(out.lines, "holder"), 0, "nobody holds the item")
    assert_eq(out.lines[2].kind, "note", "the none note still appears")
    assert_eq(out.lines[2].left,
        F.Grey("None recorded on any character"),
        "an empty guids list hedges the none note")
end

return tests
