local ns = ...

local fixture = loadfile("tests/mehloskills_plan_fixture.lua")
assert(fixture, "cannot load plan fixture")
local F = fixture()

_ = ns

local tests = {}

-- Load the modules under test into a fresh namespace, in dependency
-- order, the way the game loads them into one shared table. PlanRight
-- goes last because it reads the others at call time.
local FILES = {
    "MehloSkills/Stock.lua",
    "MehloSkills/Plan.lua",
    "MehloSkills/ProfFormat.lua",
    "MehloSkills/PlanPicks.lua",
    "MehloSkills/PlanModel.lua",
    "MehloSkills/PlanTips.lua",
    "MehloSkills/PlanRight.lua",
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

local DAY = 86400
local NOW = 1000000

-- Three characters with different classes so the painted names in the
-- send, craft and learn rows can be checked against the class hexes.
local function buildDB()
    local db = {}
    local g1 = F.char(db, "G1", "Mehl", "Oc")
    g1.class = "WARRIOR"
    local g2 = F.char(db, "G2", "Mehl", "Oa")
    g2.class = "ROGUE"
    local g3 = F.char(db, "G3", "Mehl", "On")
    g3.class = "HUNTER"
    return db
end

-- The grey wrapper every dimmed row text is painted with.
local function grey(text)
    return "|cff808080" .. text .. "|r"
end

-- The hand computed planner result the row expectations are checked
-- against: buys priced, unpriced and stale, sends both ways, one craft
-- and two learns, plus the record provenance.
local function buildResult()
    return {
        picks = { { ok = true } },
        buy = {
            { item = 101, count = 12, unit = 396, total = 4752,
                seen = NOW - DAY, old = false },
            { item = 103, count = 25, unit = 256, total = 6400,
                seen = NOW - 4 * DAY, old = true },
            { item = 100, count = 20, unit = 112, total = 2240,
                seen = NOW - DAY, old = false },
        },
        unpriced = { { item = 102, count = 12 } },
        buyTotal = 6992,
        leftOut = 2,
        oldestPrice = NOW - 4 * DAY,
        sendNow = {
            { from = "G2", to = "G1", item = 103, count = 5, place = "bank" },
            { from = "G3", to = "G1", item = 100, count = 2, place = "bags" },
        },
        sendAfter = {
            { from = "G1", to = "G2", item = 104, count = 24, place = "bags" },
        },
        craft = {
            { guid = "G1", recipe = "Smelt Bronze", out = 104, crafts = 13,
                makes = 2, forGuid = "G2" },
        },
        learn = {
            { guid = "G1", profession = "Blacksmithing", recipe = "Iron Bar",
                atSkill = 125, known = "no" },
            { guid = "G2", profession = "Engineering", recipe = "Bronze Tube",
                atSkill = 105, known = "unknown" },
        },
        oldest = { seen = NOW - 86883, guid = "G3", place = "bank" },
        undated = { { guid = "G2", place = "bank" } },
        banksUnrecorded = {},
        banksKnown = true,
        stockMissing = false,
        priceMissing = false,
    }
end

local function buildCtx(db)
    return {
        skills = db,
        now = NOW,
        itemName = function(id)
            return ({ [100] = "Coarse Stone", [101] = "Iron Ore",
                [102] = "Salt", [103] = "Tin Bar",
                [104] = "Bronze Bar" })[id]
        end,
    }
end

-- Find a row by its exact left text and hand back the row and index so
-- adjacency and ordering can be asserted.
local function find(rows, left)
    for index, row in ipairs(rows) do
        if row.left == left then
            return row, index
        end
    end
    return nil, nil
end

-- a. Section order in the full base case, plus the leading warn row.
tests.section_order = function(_, assert_eq)
    local db = buildDB()
    local ns2 = loadAll()
    local model = { picks = { { guid = "G1", profession = "Mining" } },
        result = buildResult() }
    local rows = ns2.PlanRight.Rows(model, buildCtx(db))

    assert_eq(rows[1].style, "warn", "first row style")
    assert_eq(rows[1].left,
        "Mehl Oa's bank has no date. Open it on Mehl Oa to be sure of these counts.",
        "first row text uses plain names")

    local texts = {
        "Mehl Oa's bank has no date. Open it on Mehl Oa to be sure of these counts.",
        "1. Buy " .. grey("(prices 4d ago)"),
        "Item",
        "20 Coarse Stone",
        "12 Iron Ore",
        "12 Salt",
        "25 Tin Bar",
        "Total for 4 items, 2 with no price",
        "2. Send now",
        "3. Craft first " .. grey("(counts are a floor)"),
        "4. Send after crafting",
        "5. Learn",
        "Records used",
    }
    local prev = 0
    for _, text in ipairs(texts) do
        local _, index = find(rows, text)
        assert_eq(index ~= nil, true, "row missing: " .. text)
        assert_eq(index > prev, true, "row out of order: " .. text)
        prev = index
    end

    for _, row in ipairs(rows) do
        assert_eq(string.find(row.left or "", "was recorded", 1, true) ~= nil,
            false, "unexpected was-recorded warning: " .. tostring(row.left))
    end
end

-- b. Buy rows carry the money columns and the item id; the header row
-- has the fixed column labels.
tests.buy_rows = function(_, assert_eq)
    local db = buildDB()
    local ns2 = loadAll()
    local model = { picks = { { guid = "G1", profession = "Mining" } },
        result = buildResult() }
    local rows = ns2.PlanRight.Rows(model, buildCtx(db))

    local header = find(rows, "Item")
    assert_eq(header ~= nil, true, "Item header missing")
    assert_eq(header.style, "dim", "header style")
    assert_eq(header.mid, "Each", "header mid")
    assert_eq(header.right, "Total", "header right")

    local coarse = find(rows, "20 Coarse Stone")
    assert_eq(coarse.mid, ns2.ProfFormat.Money(112), "coarse each")
    assert_eq(coarse.right, ns2.ProfFormat.Money(2240), "coarse total")
    assert_eq(coarse.itemID, 100, "coarse item id")

    local iron = find(rows, "12 Iron Ore")
    assert_eq(iron.mid, ns2.ProfFormat.Money(396), "iron each")
    assert_eq(iron.right, ns2.ProfFormat.Money(4752), "iron total")
    assert_eq(iron.itemID, 101, "iron item id")

    local salt = find(rows, "12 Salt")
    assert_eq(salt.right, "no price", "salt right")
    assert_eq(salt.mid, nil, "salt mid")
    assert_eq(salt.itemID, 102, "salt item id")
end

-- c. A stale entry reads as no price: the same plain row an unpriced
-- item gets, with no grey wrapper and no note row after it; the total
-- row names the suffix and shows the counted sum only.
tests.stale_price_reads_as_no_price = function(_, assert_eq)
    local db = buildDB()
    local ns2 = loadAll()
    local model = { picks = { { guid = "G1", profession = "Mining" } },
        result = buildResult() }
    local rows = ns2.PlanRight.Rows(model, buildCtx(db))

    local old, index = find(rows, "25 Tin Bar")
    assert_eq(old ~= nil, true, "old tin bar row missing")
    assert_eq(old.mid, nil, "old tin bar has no mid")
    assert_eq(old.right, "no price", "old tin bar right")

    local note = rows[index + 1]
    assert_eq(note == nil or note.left ~= nil
        and string.find(note.left, "Last price was", 1, true) == nil,
        true, "no note after old row")

    local total = find(rows, "Total for 4 items, 2 with no price")
    assert_eq(total ~= nil, true, "total row missing")
    assert_eq(total.style, "heading", "total style")
    assert_eq(total.rule, true, "total rule")
    assert_eq(total.right, ns2.ProfFormat.Money(6992), "total money")

    for _, row in ipairs(rows) do
        assert_eq(string.find(row.left or "", "not counted", 1, true) == nil,
            true, "unexpected not counted: " .. tostring(row.left))
        assert_eq(string.find(row.right or "", "not counted", 1, true) == nil,
            true, "unexpected not counted right: " .. tostring(row.right))
    end
end

-- d. Items sort by name ignoring case then id, and an uncached name
-- falls back to the "item N" text in the row itself.
tests.sorting = function(_, assert_eq)
    local db = buildDB()
    local ns2 = loadAll()
    local result = buildResult()
    result.buy[#result.buy + 1] = { item = 105, count = 1, unit = 100,
        total = 100, seen = NOW - DAY, old = false }
    result.buy[#result.buy + 1] = { item = 106, count = 1, unit = 100,
        total = 100, seen = NOW - DAY, old = false }
    result.buy[#result.buy + 1] = { item = 777, count = 1, unit = 100,
        total = 100, seen = NOW - DAY, old = false }
    local ctx = buildCtx(db)
    ctx.itemName = function(id)
        return ({ [100] = "Coarse Stone", [101] = "Iron Ore",
            [102] = "Salt", [103] = "Tin Bar", [104] = "Bronze Bar",
            [105] = "apple", [106] = "Zinc" })[id]
    end
    local model = { picks = { { guid = "G1", profession = "Mining" } },
        result = result }
    local rows = ns2.PlanRight.Rows(model, ctx)

    local appleIndex = select(2, find(rows, "1 apple"))
    assert_eq(appleIndex ~= nil, true, "apple row missing")
    local coarseIndex = select(2, find(rows, "20 Coarse Stone"))
    assert_eq(coarseIndex ~= nil, true, "coarse row missing")
    local tinIndex = select(2, find(rows, "25 Tin Bar"))
    assert_eq(tinIndex ~= nil, true, "tin row missing")
    local zincIndex = select(2, find(rows, "1 Zinc"))
    assert_eq(zincIndex ~= nil, true, "zinc row missing")
    assert_eq(find(rows, "1 item 777") ~= nil, true, "fallback row missing")

    assert_eq(appleIndex < coarseIndex, true,
        "apple must sort before Coarse Stone")
    assert_eq(zincIndex > tinIndex, true, "Zinc must sort last")
end

-- e. One fresh priced entry reads as a singular total with no suffix.
tests.singular_all_priced = function(_, assert_eq)
    local db = buildDB()
    local ns2 = loadAll()
    local result = buildResult()
    result.buy = { { item = 100, count = 1, unit = 112, total = 112,
        seen = NOW - DAY, old = false } }
    result.unpriced = {}
    result.buyTotal = 112
    local model = { picks = { { guid = "G1", profession = "Mining" } },
        result = result }
    local rows = ns2.PlanRight.Rows(model, buildCtx(db))

    local total = find(rows, "Total for 1 item, all priced")
    assert_eq(total ~= nil, true, "singular total row missing")
    assert_eq(total.right, ns2.ProfFormat.Money(112), "singular total money")
end

-- f. Send sections: a group row per from and to pair, item rows under
-- it, the worn note only after send now, and no right column after
-- crafting.
tests.send_rows = function(_, assert_eq)
    local db = buildDB()
    local ns2 = loadAll()
    local model = { picks = { { guid = "G1", profession = "Mining" } },
        result = buildResult() }
    local rows = ns2.PlanRight.Rows(model, buildCtx(db))

    local who = function(guid)
        return ns2.ProfFormat.Who({ skillsDB = db }, guid)
    end
    local worn = "Worn and soulbound items are never listed."

    local nowGroup, nowIndex = find(rows, who("G2") .. " to " .. who("G1"))
    assert_eq(nowGroup ~= nil, true, "send now group row missing")
    assert_eq(nowGroup.gap, 3, "group row gap")
    local tinSend = rows[nowIndex + 1]
    assert_eq(tinSend.left, "5 Tin Bar", "send now item label")
    assert_eq(tinSend.right, "from bank", "send now item right")
    assert_eq(tinSend.indent, 14, "send now item indent")
    assert_eq(tinSend.itemID, 103, "send now item id")

    local secondGroup, secondIndex = find(rows, who("G3") .. " to " .. who("G1"))
    assert_eq(secondGroup ~= nil, true, "second group row missing")
    local coarseSend = rows[secondIndex + 1]
    assert_eq(coarseSend.left, "2 Coarse Stone", "second item label")
    assert_eq(coarseSend.right, "from bags", "second item right")

    local wornRow, wornIndex = find(rows, worn)
    assert_eq(wornRow ~= nil, true, "worn note missing")
    assert_eq(wornRow.style, "note", "worn note style")

    local afterGroup, afterIndex = find(rows, who("G1") .. " to " .. who("G2"))
    assert_eq(afterGroup ~= nil, true, "send after group row missing")
    local bronzeSend = rows[afterIndex + 1]
    assert_eq(bronzeSend.left, "24 Bronze Bar", "send after item label")
    assert_eq(bronzeSend.right, nil, "send after has no right")
    assert_eq(bronzeSend.indent, 14, "send after item indent")

    local afterHeadingIndex = select(2, find(rows, "4. Send after crafting"))
    assert_eq(wornIndex < afterHeadingIndex, true,
        "worn note must not appear after crafting")
end

-- g. Craft rows name the crafter, the recipe and the recipient, with
-- the floor wording and the floor tip.
tests.craft_rows = function(_, assert_eq)
    local db = buildDB()
    local ns2 = loadAll()
    local model = { picks = { { guid = "G1", profession = "Mining" } },
        result = buildResult() }
    local rows = ns2.PlanRight.Rows(model, buildCtx(db))

    local who = function(guid)
        return ns2.ProfFormat.Who({ skillsDB = db }, guid)
    end
    local craft = find(rows, who("G1") .. ": Smelt Bronze, for " .. who("G2"))
    assert_eq(craft ~= nil, true, "craft row missing")
    assert_eq(craft.right, "at least 13 crafts", "craft right")
    assert_eq(craft.indent, 22, "craft indent")
    assert_eq(craft.tip ~= nil, true, "craft tip missing")
    assert_eq(craft.tip.title, "At least 13 crafts", "craft tip title")

    local result = buildResult()
    result.craft = { { guid = "G1", recipe = "Smelt Bronze", out = 104,
        crafts = 1, makes = 2, forGuid = "G2" } }
    local single = ns2.PlanRight.Rows(
        { picks = { { guid = "G1", profession = "Mining" } }, result = result },
        buildCtx(db))
    local singleRow = find(single, who("G1") .. ": Smelt Bronze, for " .. who("G2"))
    assert_eq(singleRow ~= nil, true, "single craft row missing")
    assert_eq(singleRow.right, "at least 1 craft", "singular craft right")
end

-- h. Learn rows name the learner and the recipe, with the unknown note
-- only on the unconfirmed one.
tests.learn_rows = function(_, assert_eq)
    local db = buildDB()
    local ns2 = loadAll()
    local model = { picks = { { guid = "G1", profession = "Mining" } },
        result = buildResult() }
    local rows = ns2.PlanRight.Rows(model, buildCtx(db))

    local who = function(guid)
        return ns2.ProfFormat.Who({ skillsDB = db }, guid)
    end
    local iron = find(rows, who("G1") .. ": Iron Bar")
    assert_eq(iron ~= nil, true, "iron bar learn row missing")
    assert_eq(iron.right, "at skill 125", "iron bar right")

    local tube = find(rows, who("G2") .. ": Bronze Tube")
    assert_eq(tube ~= nil, true, "bronze tube learn row missing")
    assert_eq(tube.right, "at skill 105, if not learned yet",
        "bronze tube right")
end

-- i. The records section lists the provenance rows in order, and is
-- absent entirely when no record contributed anything.
tests.records_used = function(_, assert_eq)
    local db = buildDB()
    local ns2 = loadAll()
    local model = { picks = { { guid = "G1", profession = "Mining" } },
        result = buildResult() }
    local rows = ns2.PlanRight.Rows(model, buildCtx(db))

    local _, headingIndex = find(rows, "Records used")
    assert_eq(headingIndex ~= nil, true, "records heading missing")

    local oldest = rows[headingIndex + 1]
    assert_eq(oldest.left, "Oldest record used", "oldest label")
    assert_eq(oldest.right, "Mehl On's bank, 1d ago", "oldest right")
    local undated = rows[headingIndex + 2]
    assert_eq(undated.left, "Mehl Oa's bank", "undated label")
    assert_eq(undated.right, "age not recorded", "undated right")
    local prices = rows[headingIndex + 3]
    assert_eq(prices.left, "Prices", "prices label")
    assert_eq(prices.right, "4d ago", "prices right")

    local bare = buildResult()
    bare.oldest = nil
    bare.undated = {}
    bare.oldestPrice = nil
    local bareRows = ns2.PlanRight.Rows(
        { picks = { { guid = "G1", profession = "Mining" } }, result = bare },
        buildCtx(db))
    local _, bareIndex = find(bareRows, "Records used")
    assert_eq(bareIndex, nil, "records heading must be absent")
end

-- j. A bank record older than three days raises its own warning.
tests.old_record_warning = function(_, assert_eq)
    local db = buildDB()
    local ns2 = loadAll()
    local result = buildResult()
    result.oldest = { seen = NOW - 5 * DAY, guid = "G3", place = "bank" }
    result.undated = {}
    local model = { picks = { { guid = "G1", profession = "Mining" } },
        result = result }
    local rows = ns2.PlanRight.Rows(model, buildCtx(db))

    local warn = find(rows,
        "Mehl On's bank was recorded 5d ago. Open it on Mehl On to refresh these counts.")
    assert_eq(warn ~= nil, true, "stale record warning missing")
    assert_eq(warn.style, "warn", "stale record warning style")
end

-- k. Unrecorded banks warn per name for one, as a joined list for
-- several, and not at all when the banks are marked known.
tests.banks_unrecorded = function(_, assert_eq)
    local db = buildDB()
    local ns2 = loadAll()

    local single = buildResult()
    single.banksUnrecorded = { { guid = "G3" } }
    local singleRows = ns2.PlanRight.Rows(
        { picks = { { guid = "G1", profession = "Mining" } }, result = single },
        buildCtx(db))
    local one = find(singleRows,
        "Mehl On's bank is not recorded yet. Open the bank on Mehl On to record it.")
    assert_eq(one ~= nil, true, "single bank warning missing")
    assert_eq(one.style, "warn", "single bank warning style")

    local two = buildResult()
    two.banksUnrecorded = { { guid = "G3" }, { guid = "G2" } }
    local twoRows = ns2.PlanRight.Rows(
        { picks = { { guid = "G1", profession = "Mining" } }, result = two },
        buildCtx(db))
    assert_eq(find(twoRows,
        "Banks not recorded yet: Mehl On, Mehl Oa. Open the bank on each to record it.")
        ~= nil, true, "joined bank warning missing")

    local known = buildResult()
    known.banksUnrecorded = { { guid = "G3" } }
    known.banksKnown = false
    local knownRows = ns2.PlanRight.Rows(
        { picks = { { guid = "G1", profession = "Mining" } }, result = known },
        buildCtx(db))
    assert_eq(find(knownRows,
        "Mehl On's bank is not recorded yet. Open the bank on Mehl On to record it.")
        == nil, true, "bank warning must be suppressed")
end

-- l. With Mehlo Bags missing the holdings warning leads and the
-- undated rows are suppressed even when undated entries are handed in.
tests.missing_bags = function(_, assert_eq)
    local db = buildDB()
    local ns2 = loadAll()
    local result = buildResult()
    result.stockMissing = true
    result.oldest = nil
    result.banksKnown = false
    result.sendNow = {}
    result.sendAfter = {}
    result.craft = {}
    local model = { picks = { { guid = "G1", profession = "Mining" } },
        result = result }
    local rows = ns2.PlanRight.Rows(model, buildCtx(db))

    assert_eq(rows[1].style, "warn", "holdings warning style")
    assert_eq(rows[1].left,
        "Holdings are not recorded yet, because Mehlo Bags is not installed. "
        .. "The plan lists everything to buy.",
        "holdings warning text")
    for _, row in ipairs(rows) do
        assert_eq(string.find(row.left or "", "has no date", 1, true) ~= nil,
            false, "undated row must be suppressed: " .. tostring(row.left))
    end
end

-- m. With Mehlo Market missing the buy section degrades to plain rows
-- without columns, without a header and without a total.
tests.missing_market = function(_, assert_eq)
    local db = buildDB()
    local ns2 = loadAll()
    local result = buildResult()
    result.priceMissing = true
    result.buy = {}
    result.unpriced = { { item = 100, count = 20 }, { item = 101, count = 12 } }
    result.oldestPrice = nil
    local model = { picks = { { guid = "G1", profession = "Mining" } },
        result = result }
    local rows = ns2.PlanRight.Rows(model, buildCtx(db))

    local heading, headingIndex = find(rows, "1. Buy")
    assert_eq(heading ~= nil, true, "plain buy heading missing")
    local note = rows[headingIndex + 1]
    assert_eq(note.left, "Mehlo Market is not installed, so there are no prices.",
        "market note text")
    local coarse = rows[headingIndex + 2]
    assert_eq(coarse.left, "20 Coarse Stone", "plain coarse row")
    assert_eq(coarse.mid, nil, "plain coarse mid")
    assert_eq(coarse.right, nil, "plain coarse right")
    local iron = rows[headingIndex + 3]
    assert_eq(iron.left, "12 Iron Ore", "plain iron row")
    assert_eq(iron.mid, nil, "plain iron mid")
    assert_eq(iron.right, nil, "plain iron right")

    assert_eq(find(rows, "Item") == nil, true, "header must be absent")
    for _, row in ipairs(rows) do
        assert_eq(string.find(row.left or "", "Total for ", 1, true) == nil,
            true, "total row must be absent: " .. tostring(row.left))
    end
end

-- n. Both addons missing at once: the holdings warning then the market
-- note, and the walk does not throw.
tests.both_missing = function(_, assert_eq)
    local db = buildDB()
    local ns2 = loadAll()
    local result = buildResult()
    result.stockMissing = true
    result.priceMissing = true
    local model = { picks = { { guid = "G1", profession = "Mining" } },
        result = result }
    local rows = ns2.PlanRight.Rows(model, buildCtx(db))

    assert_eq(rows[1].style, "warn", "holdings warning style")
    assert_eq(rows[1].left,
        "Holdings are not recorded yet, because Mehlo Bags is not installed. "
        .. "The plan lists everything to buy.",
        "holdings warning text")
    assert_eq(string.find(rows[2].left or "", "1. Buy", 1, true), 1,
        "buy heading row")
    assert_eq(rows[3].style, "note", "market note style")
    assert_eq(rows[3].left, "Mehlo Market is not installed, so there are no prices.",
        "market note text")
end

-- o. With no picks checked, or with no planner result at all, the pane
-- is exactly one note row.
tests.nothing_checked = function(_, assert_eq)
    local db = buildDB()
    local ns2 = loadAll()
    local rows = ns2.PlanRight.Rows(
        { picks = { { guid = "G1", profession = "Mining" } },
            result = buildResult() },
        buildCtx(db))
    assert_eq(#rows > 1, true, "base case should have many rows")

    local none = ns2.PlanRight.Rows(
        { result = { picks = {}, buy = buildResult().buy } },
        buildCtx(db))
    assert_eq(#none, 1, "empty picks row count")
    assert_eq(none[1].style, "note", "empty picks style")
    assert_eq(none[1].left,
        "Nothing is checked. Check a profession at the left to plan it.",
        "empty picks text")

    local failed = ns2.PlanRight.Rows(
        { picks = { { guid = "G1", profession = "Mining" } } }, buildCtx(db))
    assert_eq(#failed, 1, "nil result row count")
    assert_eq(failed[1].left, "The plan could not be worked out.",
        "nil result text")
end

-- p. With every list empty the pane is one closing note; with only a
-- warning present the note follows the warning.
tests.nothing_to_do = function(_, assert_eq)
    local db = buildDB()
    local ns2 = loadAll()
    local result = buildResult()
    result.buy = {}
    result.unpriced = {}
    result.sendNow = {}
    result.sendAfter = {}
    result.craft = {}
    result.learn = {}
    result.undated = {}
    result.banksUnrecorded = {}
    result.oldest = nil
    result.oldestPrice = nil
    local model = { picks = { { guid = "G1", profession = "Mining" } },
        result = result }
    local rows = ns2.PlanRight.Rows(model, buildCtx(db))

    assert_eq(#rows, 1, "empty plan row count")
    assert_eq(rows[1].left, "Nothing to buy, send, craft or learn for these picks.",
        "empty plan text")

    local warned = buildResult()
    warned.buy = {}
    warned.unpriced = {}
    warned.sendNow = {}
    warned.sendAfter = {}
    warned.craft = {}
    warned.learn = {}
    warned.undated = {}
    warned.banksUnrecorded = {}
    warned.stockMissing = true
    warned.oldest = nil
    warned.oldestPrice = nil
    local warnedRows = ns2.PlanRight.Rows(
        { picks = { { guid = "G1", profession = "Mining" } }, result = warned },
        buildCtx(db))
    assert_eq(#warnedRows, 2, "warnings-only row count")
    assert_eq(warnedRows[1].style, "warn", "warnings-only warn style")
    assert_eq(warnedRows[1].left,
        "Holdings are not recorded yet, because Mehlo Bags is not installed. "
        .. "The plan lists everything to buy.",
        "warnings-only warn text")
    assert_eq(warnedRows[2].style, "note", "warnings-only note style")
    assert_eq(warnedRows[2].left,
        "Nothing to buy, send, craft or learn for these picks.",
        "warnings-only note text")
end

-- q. Sections that shrink to nothing drop their headings, and the send
-- after heading follows the buy total directly.
tests.empty_sections = function(_, assert_eq)
    local db = buildDB()
    local ns2 = loadAll()
    local result = buildResult()
    result.sendNow = {}
    result.craft = {}
    local model = { picks = { { guid = "G1", profession = "Mining" } },
        result = result }
    local rows = ns2.PlanRight.Rows(model, buildCtx(db))

    assert_eq(find(rows, "2. Send now") == nil, true, "send now must be absent")
    assert_eq(find(rows, "3. Craft first " .. grey("(counts are a floor)"))
        == nil, true, "craft heading must be absent")

    local _, totalIndex = find(rows,
        "Total for 4 items, 2 with no price")
    assert_eq(totalIndex ~= nil, true, "total row missing")
    local afterHeadingIndex = select(2, find(rows, "2. Send after crafting"))
    assert_eq(afterHeadingIndex ~= nil, true, "send after heading missing")
    assert_eq(afterHeadingIndex, totalIndex + 1,
        "send after heading must follow the buy total")
end

-- r. Three hundred buy entries build without error and keep the total
-- suffix honest.
tests.long_lists = function(_, assert_eq)
    local db = buildDB()
    local ns2 = loadAll()
    local result = buildResult()
    local buy = {}
    for id = 1000, 1299 do
        buy[#buy + 1] = { item = id, count = 1, unit = 100, total = 100,
            seen = NOW - DAY, old = false }
    end
    result.buy = buy
    local model = { picks = { { guid = "G1", profession = "Mining" } },
        result = result }
    local rows = ns2.PlanRight.Rows(model, buildCtx(db))

    assert_eq(#rows >= 300, true, "row count must cover the long list")
    local total = find(rows, "Total for 301 items, 1 with no price")
    assert_eq(total ~= nil, true, "long list total row missing")
end

-- s. The builder never throws on junk input; it answers with a table.
tests.junk_input = function(_, assert_eq)
    local ns2 = loadAll()
    local junkRows = ns2.PlanRight.Rows(nil, nil)
    assert_eq(type(junkRows), "table", "nil input must return a table")

    local damagedRows = ns2.PlanRight.Rows(
        { result = { picks = { 1 }, buy = "x" } }, {})
    assert_eq(type(damagedRows), "table", "damaged input must return a table")
end

-- t. The builder must not mutate the planner result it is handed.
tests.no_mutation = function(_, assert_eq)
    local db = buildDB()
    local ns2 = loadAll()
    local result = buildResult()
    local beforeBuy = F.copy(result.buy)
    local beforeUnpriced = F.copy(result.unpriced)

    local model = { picks = { { guid = "G1", profession = "Mining" } },
        result = result }
    _ = ns2.PlanRight.Rows(model, buildCtx(db))

    assert_eq(F.same(beforeBuy, result.buy), true, "buy list must not change")
    assert_eq(F.same(beforeUnpriced, result.unpriced), true,
        "unpriced list must not change")
end

-- u. With send after empty the numbers close up: buy, send now, craft
-- and learn number 1 to 4 with no gap, and no fifth heading remains.
tests.numbers_close_up_without_send_after = function(_, assert_eq)
    local db = buildDB()
    local ns2 = loadAll()
    local result = buildResult()
    result.sendAfter = {}
    local model = { picks = { { guid = "G1", profession = "Mining" } },
        result = result }
    local rows = ns2.PlanRight.Rows(model, buildCtx(db))

    local texts = {
        "1. Buy " .. grey("(prices 4d ago)"),
        "2. Send now",
        "3. Craft first " .. grey("(counts are a floor)"),
        "4. Learn",
    }
    local prev = 0
    for _, text in ipairs(texts) do
        local _, index = find(rows, text)
        assert_eq(index ~= nil, true, "row missing: " .. text)
        assert_eq(index > prev, true, "row out of order: " .. text)
        prev = index
    end
    assert_eq(find(rows, "5. Learn") == nil, true, "no fifth heading")
end

-- v. With nothing to buy at all the send now section takes number 1
-- and the rest close up behind it.
tests.numbers_close_up_without_buy = function(_, assert_eq)
    local db = buildDB()
    local ns2 = loadAll()
    local result = buildResult()
    result.buy = {}
    result.unpriced = {}
    result.oldestPrice = nil
    local model = { picks = { { guid = "G1", profession = "Mining" } },
        result = result }
    local rows = ns2.PlanRight.Rows(model, buildCtx(db))

    local texts = {
        "1. Send now",
        "2. Craft first " .. grey("(counts are a floor)"),
        "3. Send after crafting",
        "4. Learn",
    }
    local prev = 0
    for _, text in ipairs(texts) do
        local _, index = find(rows, text)
        assert_eq(index ~= nil, true, "row missing: " .. text)
        assert_eq(index > prev, true, "row out of order: " .. text)
        prev = index
    end
    local headings = {}
    for _, row in ipairs(rows) do
        if row.style == "heading"
            and string.find(row.left or "", "^%d+%. ") then
            table.insert(headings, row)
        end
    end
    assert_eq(#headings > 0, true, "numbered heading rows missing")
    assert_eq(string.find(headings[1].left or "", "1. Send now", 1, true), 1,
        "first heading must be send now")
end

-- w. With every section present the numbering is 1 to 5 as before.
tests.numbers_full_set_unchanged = function(_, assert_eq)
    local db = buildDB()
    local ns2 = loadAll()
    local model = { picks = { { guid = "G1", profession = "Mining" } },
        result = buildResult() }
    local rows = ns2.PlanRight.Rows(model, buildCtx(db))

    local texts = {
        "1. Buy " .. grey("(prices 4d ago)"),
        "2. Send now",
        "3. Craft first " .. grey("(counts are a floor)"),
        "4. Send after crafting",
        "5. Learn",
    }
    local prev = 0
    for _, text in ipairs(texts) do
        local _, index = find(rows, text)
        assert_eq(index ~= nil, true, "row missing: " .. text)
        assert_eq(index > prev, true, "row out of order: " .. text)
        prev = index
    end
end

-- x. When every checked profession reached its goal the pane is exactly
-- one note row, with no warnings and no records.
tests.all_reached_is_one_line = function(_, assert_eq)
    local db = buildDB()
    local ns2 = loadAll()
    local model = { picks = { { reached = true }, { reached = true } },
        allReached = true, result = buildResult() }
    local rows = ns2.PlanRight.Rows(model, buildCtx(db))

    assert_eq(#rows, 1, "all reached row count")
    assert_eq(rows[1].style, "note", "all reached style")
    assert_eq(rows[1].left,
        "Every checked profession has reached its goal. For a new goal, "
        .. "pick a number or uncheck and check one.",
        "all reached text")
end

-- x2. One reached and one open pick plans the open one: the usual
-- sections appear and the nothing-checked row does not.
tests.one_reached_one_open_plans_the_open_one = function(_, assert_eq)
    local db = buildDB()
    local ns2 = loadAll()
    local model = { picks = { { reached = true }, { reached = false } },
        allReached = false, result = buildResult() }
    local rows = ns2.PlanRight.Rows(model, buildCtx(db))

    assert_eq(find(rows, "1. Buy " .. grey("(prices 4d ago)")) ~= nil, true,
        "buy heading missing")
    assert_eq(find(rows, "2. Send now") ~= nil, true, "send now missing")
    assert_eq(find(rows,
        "Nothing is checked. Check a profession at the left to plan it.")
        == nil, true, "nothing-checked row must be absent")
end

-- x3. The nothing-checked test reads model.picks, so an empty pick
-- table on the model gives the note even with a populated result.
tests.nothing_checked_uses_model_picks = function(_, assert_eq)
    local db = buildDB()
    local ns2 = loadAll()
    local result = buildResult()
    result.picks = {}
    local rows = ns2.PlanRight.Rows(
        { picks = {}, result = result }, buildCtx(db))

    assert_eq(#rows, 1, "nothing checked row count")
    assert_eq(rows[1].style, "note", "nothing checked style")
    assert_eq(rows[1].left,
        "Nothing is checked. Check a profession at the left to plan it.",
        "nothing checked text")
end

-- x4. A buy entry with fractional unit and total still renders money
-- text in the columns instead of the "no price" fallback.
tests.buy_rows_render_fractional_money = function(_, assert_eq)
    local db = buildDB()
    local ns2 = loadAll()
    local result = buildResult()
    result.buy = { { item = 100, count = 20, unit = 112.5, total = 2250.4,
        seen = NOW - DAY, old = false } }
    result.unpriced = {}
    result.buyTotal = 2250.4
    local model = { picks = { { guid = "G1", profession = "Mining" } },
        result = result }
    local rows = ns2.PlanRight.Rows(model, buildCtx(db))

    local coarse = find(rows, "20 Coarse Stone")
    assert_eq(coarse ~= nil, true, "fractional buy row missing")
    assert_eq(coarse.mid, ns2.ProfFormat.Money(112.5), "fractional each")
    assert_eq(coarse.mid == nil or coarse.mid == "no price", false,
        "a fractional unit must not read as no price")
    assert_eq(coarse.right, ns2.ProfFormat.Money(2250.4), "fractional total")
    assert_eq(coarse.right == nil or coarse.right == "no price", false,
        "a fractional total must not read as no price")
end

-- x5. An alternative whose saving is not a finite number still builds
-- the pane, and the note drops the amount instead of breaking.
tests.cheaper_way_note_with_infinite_savings = function(_, assert_eq)
    local db = buildDB()
    local ns2 = loadAll()
    local model = { picks = { { guid = "G1", profession = "Mining" } },
        result = buildResult(), cheaperTotal = math.huge,
        alternatives = { [1] = { { show = true, saveCopper = math.huge } } } }
    local rows = ns2.PlanRight.Rows(model, buildCtx(db))
    assert_eq(type(rows), "table", "infinite savings must not break the build")

    local note = nil
    for _, row in ipairs(rows) do
        if row.style == "note"
            and string.find(row.left or "", "The cheaper way is shown below", 1, true) then
            note = row
        end
    end
    assert_eq(note ~= nil, true, "cheaper way note missing")
    assert_eq(note.left,
        "The cheaper way is shown below. It spends less overall.",
        "an unshowable saving leaves the amount out")
end

return tests
