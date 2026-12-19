local ns = ...

-- Recorded / Guids / Counts / Memo over the stock index: whether a
-- character's place was ever scanned, which guids the saved data held,
-- and the raw counts a viewer can use per place. None of the four
-- functions exist yet, so every test fails until they land.

-- A fresh module per test, matching the style of
-- tests/mehloskills_stock_test.lua: a clean ns2 per loadfile so no
-- module state leaks between tests.
local function loadStock()
    local ns2 = {}
    local chunk = loadfile("MehloSkills/Stock.lua")
    assert(chunk, "cannot load MehloSkills/Stock.lua")
    chunk("MehloSkills", ns2)
    local Stock = ns2.Stock
    assert(type(Stock) == "table", "Stock.lua did not define ns.Stock")
    return ns2, Stock
end

-- A bare record, unlike the one in the other test file: every place
-- field starts absent so each test states exactly what was recorded.
local function record(lastSeen)
    return { lastSeen = lastSeen }
end

local tests = {}

function tests.recorded_bags_matches_known(_, assert_eq)
    local _, Stock = loadStock()
    local db = { characters = {
        scanned = record(1000),
        unscanned = record(1000),
    } }
    -- Only a bag list marks bags as recorded, empty or not; this is the
    -- same rule Stock.Known applies to a whole record.
    db.characters.scanned.bagItems = {}
    local index = Stock.Build(db)
    assert_eq(Stock.Recorded(index, "scanned", "bags"), true,
        "a record with a bag list has bags recorded")
    assert_eq(Stock.Recorded(index, "unscanned", "bags"), false,
        "a record without a bag list has no recorded bags")
    assert_eq(Stock.Recorded(index, "zzz", "bags"), false,
        "an unknown guid has no recorded bags")
end

function tests.recorded_bank_four_ways(_, assert_eq)
    local _, Stock = loadStock()
    local db = { characters = {
        never = record(1000),
        opened = record(1000),
        stamped = record(1000),
        tabbed = record(1000),
        zeroStamp = record(1000),
        seenFalse = record(1000),
    } }
    -- Four shapes count as recorded: an opened bank flag, a scan stamp
    -- above zero, a non empty flat list, or a tab that holds items.
    db.characters.opened.bankSeen = true
    db.characters.opened.bankItems = {}
    db.characters.stamped.bankScannedAt = 500
    db.characters.tabbed.bankTabs = { [5] = { items = { { itemID = 1, count = 1 } } } }
    -- Two near misses: a zero stamp says never scanned, and a false
    -- seen flag says never opened, so neither counts as recorded.
    db.characters.zeroStamp.bankScannedAt = 0
    db.characters.seenFalse.bankSeen = false
    local index = Stock.Build(db)
    assert_eq(Stock.Recorded(index, "never", "bank"), false,
        "no bank fields means never recorded")
    assert_eq(Stock.Recorded(index, "opened", "bank"), true,
        "bankSeen true with empty items is recorded")
    assert_eq(Stock.Recorded(index, "stamped", "bank"), true,
        "a bankScannedAt number alone is recorded")
    assert_eq(Stock.Recorded(index, "tabbed", "bank"), true,
        "one tab with an items table is recorded")
    assert_eq(Stock.Recorded(index, "zeroStamp", "bank"), false,
        "bankScannedAt 0 alone is never recorded")
    assert_eq(Stock.Recorded(index, "seenFalse", "bank"), false,
        "bankSeen false alone is never recorded")
end

function tests.recorded_mail_empty_counts(_, assert_eq)
    local _, Stock = loadStock()
    local db = { characters = {
        mailed = record(1000),
        none = record(1000),
    } }
    -- An empty mail list still says the mail was read; no list at all
    -- says the mail was never looked at.
    db.characters.mailed.mailItems = {}
    local index = Stock.Build(db)
    assert_eq(Stock.Recorded(index, "mailed", "mail"), true,
        "an empty mail list is recorded")
    assert_eq(Stock.Recorded(index, "none", "mail"), false,
        "no mail list is not recorded")
end

function tests.recorded_bad_input(_, assert_eq)
    local _, Stock = loadStock()
    local index = Stock.Build({ characters = { a = record(1000) } })
    -- Every bad input answers false instead of throwing, so callers
    -- never need to guard the shape themselves.
    assert_eq(Stock.Recorded(nil, "a", "bags"), false, "a nil index is false")
    assert_eq(Stock.Recorded({}, "a", "bags"), false, "an empty index is false")
    assert_eq(Stock.Recorded("x", "a", "bags"), false, "a string index is false")
    assert_eq(Stock.Recorded(index, nil, "bags"), false, "a nil guid is false")
    assert_eq(Stock.Recorded(index, 5, "bags"), false, "a number guid is false")
    assert_eq(Stock.Recorded(index, "a", "equipped"), false,
        "equipped is not a place this module reads")
    assert_eq(Stock.Recorded(index, "a", nil), false, "a nil place is false")
end

function tests.guids_sorted_fresh(_, assert_eq)
    local _, Stock = loadStock()
    local db = { characters = {
        zeta = record(1000),
        alpha = record(1000),
        mid = record(1000),
        broken = "not a record",
        [5] = record(1000),
    } }
    -- Guids come from the saved data keys, so out of order insertion
    -- still yields an ascending list, and junk rows never appear.
    local index = Stock.Build(db)
    local guids = Stock.Guids(index)
    assert_eq(#guids, 3, "only table records under string keys are listed")
    assert_eq(guids[1], "alpha", "the list is sorted ascending")
    assert_eq(guids[2], "mid", "the list is sorted ascending")
    assert_eq(guids[3], "zeta", "the list is sorted ascending")
    -- A new list per call: mutating one answer cannot corrupt the next.
    guids[1] = "hacked"
    local again = Stock.Guids(index)
    assert_eq(again[1], "alpha", "mutating the returned list changes nothing")
    -- Bad indexes answer an empty list rather than throwing.
    assert_eq(#Stock.Guids(nil), 0, "a nil index gives an empty list")
    assert_eq(#Stock.Guids({}), 0, "an empty index gives an empty list")
end

function tests.counts_places_split(_, assert_eq)
    local _, Stock = loadStock()
    local db = { characters = {
        viewer = record(1000),
        other = record(1000),
    } }
    -- The viewer holds 14 bags, 1 bank, 3 mail; the other character's
    -- 5 bags include 2 bound copies that only the owner can use.
    db.characters.viewer.bagItems = { { itemID = 2841, count = 14 } }
    db.characters.viewer.bankItems = { { itemID = 2841, count = 1 } }
    db.characters.viewer.mailItems = { { itemID = 2841, count = 3 } }
    db.characters.other.bagItems = {
        { itemID = 2841, count = 3 },
        { itemID = 2841, count = 2, isBound = true },
    }
    local index = Stock.Build(db)
    local counts = Stock.Counts(index, 2841, "viewer")
    assert_eq(type(counts) == "table" and counts.bags or -1, 14,
        "bags is the viewer's own bag count")
    assert_eq(counts.bagsBank, 15, "bagsBank adds the viewer's bank")
    assert_eq(counts.own, 18, "own adds the viewer's mail too")
    -- The other character's 3 unbound copies are material, its 2 bound
    -- copies are not, so all is 18 + 3 and not 18 + 5.
    assert_eq(counts.all, 21, "all drops bound copies on other characters")
end

function tests.counts_bound_own_kept(_, assert_eq)
    local _, Stock = loadStock()
    local db = { characters = { viewer = record(1000) } }
    -- The viewer's own bound copies stay usable for the viewer, so they
    -- count in every bucket, including all.
    db.characters.viewer.bagItems = { { itemID = 2841, count = 6, isBound = true } }
    local index = Stock.Build(db)
    local counts = Stock.Counts(index, 2841, "viewer")
    assert_eq(counts.bags, 6, "own bound copies count in bags")
    assert_eq(counts.bagsBank, 6, "own bound copies count in bagsBank")
    assert_eq(counts.own, 6, "own bound copies count in own")
    assert_eq(counts.all, 6, "own bound copies count in all")
end

function tests.counts_empty_zero(_, assert_eq)
    local _, Stock = loadStock()
    local db = { characters = { viewer = record(1000) } }
    db.characters.viewer.bagItems = { { itemID = 2840, count = 1 } }
    local index = Stock.Build(db)
    -- An unknown item and a bad index both answer a fresh table of four
    -- zeros instead of nil, so callers can add fields without checks.
    local unknown = Stock.Counts(index, 2841, "viewer")
    assert_eq(unknown.bags, 0, "an unknown item gives zero bags")
    assert_eq(unknown.bagsBank, 0, "an unknown item gives zero bagsBank")
    assert_eq(unknown.own, 0, "an unknown item gives zero own")
    assert_eq(unknown.all, 0, "an unknown item gives zero all")
    local bad = Stock.Counts(nil, 2841, "viewer")
    assert_eq(bad.bags, 0, "a bad index gives zero bags")
    assert_eq(bad.bagsBank, 0, "a bad index gives zero bagsBank")
    assert_eq(bad.own, 0, "a bad index gives zero own")
    assert_eq(bad.all, 0, "a bad index gives zero all")
end

function tests.memo_same_table(_, assert_eq)
    local _, Stock = loadStock()
    local db = { characters = {
        viewer = record(1000),
        other = record(1000),
    } }
    db.characters.viewer.bagItems = { { itemID = 2841, count = 2 } }
    db.characters.other.bankItems = { { itemID = 2841, count = 4 } }
    local index = Stock.Build(db)
    local counts = Stock.Memo(index, "viewer")
    assert_eq(type(counts) == "function", true, "Memo returns a function")
    local first = counts(2841)
    local second = counts(2841)
    assert_eq(first == second, true,
        "the same item answers the very same table")
    assert_eq(first.bags, 2, "the memo answer matches the bags count")
    assert_eq(first.all, 6, "the memo answer matches the total count")
    local direct = Stock.Counts(index, 2841, "viewer")
    assert_eq(first.bags, direct.bags, "the memo bags match Counts")
    assert_eq(first.bagsBank, direct.bagsBank, "the memo bagsBank match Counts")
    assert_eq(first.own, direct.own, "the memo own match Counts")
    assert_eq(first.all, direct.all, "the memo all match Counts")
end

function tests.memo_fresh_per_call(_, assert_eq)
    local _, Stock = loadStock()
    local db = { characters = { viewer = record(1000) } }
    db.characters.viewer.bagItems = { { itemID = 2841, count = 2 } }
    local index = Stock.Build(db)
    -- Each Memo call builds its own cache, so two viewers or two calls
    -- never share memo state.
    local first = Stock.Memo(index, "viewer")(2841)
    local second = Stock.Memo(index, "viewer")(2841)
    assert_eq(first == second, false,
        "two Memo calls give independent closures")
    assert_eq(second.bags, 2, "the second memo still answers correctly")
end

return tests
