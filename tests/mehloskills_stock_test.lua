local ns = ...

-- The stock index over the bag addon's saved data: what each character
-- holds where, what another character can actually use, and how many
-- crafts the reagents allow. The module does not exist yet, so every
-- test fails until MehloSkills/Stock.lua lands.

-- A fresh module per test, because Stock.builds is module state and the
-- caching tests need a clean counter.
local function loadStock()
    local ns2 = {}
    local chunk = loadfile("MehloSkills/Stock.lua")
    assert(chunk, "cannot load MehloSkills/Stock.lua")
    chunk("MehloSkills", ns2)
    local Stock = ns2.Stock
    assert(type(Stock) == "table", "Stock.lua did not define ns.Stock")
    return ns2, Stock
end

local function record(lastSeen, bankScannedAt)
    return {
        lastSeen = lastSeen,
        bankScannedAt = bankScannedAt,
        bagItems = {},
        bankItems = {},
        bankTabs = {},
        mailItems = {},
        equipped = {},
    }
end

-- The holder entry a guid holds in one place, plus how many holder
-- entries that guid has at all. Stock.Holders returns entries for every
-- character, so tests that care about one guid must filter by it.
local function holderOf(holders, guid, place)
    local found = nil
    for _, holder in ipairs(holders) do
        if holder.guid == guid then
            if holder.place == place then
                found = holder
            end
        end
    end
    return found
end

local function holderCount(holders, guid)
    local n = 0
    for _, holder in ipairs(holders) do
        if holder.guid == guid then
            n = n + 1
        end
    end
    return n
end

local function bankOf(holders, guid)
    return holderOf(holders, guid, "bank"), holderCount(holders, guid)
end

local function holdersFor(Stock, index, itemID, viewerGuid)
    local out = {}
    for _, holder in ipairs(Stock.Holders(index, itemID, viewerGuid)) do
        out[#out + 1] = holder.guid .. "/" .. holder.place .. "=" .. holder.count
            .. "@" .. tostring(holder.seen)
    end
    return out
end

local tests = {}

function tests.StockHoldersAcrossCharacters(_, assert_eq)
    local _, Stock = loadStock()
    local db = {
        characters = {
            a = record(1000, 500),
            b = record(1000, 500),
            c = record(1000, 500),
        },
    }
    local ra, rb, rc = db.characters.a, db.characters.b, db.characters.c
    -- Two stacks of one item in one place merge into a single holder.
    ra.bagItems = { { itemID = 2840, count = 3 }, { itemID = 2840, count = 2 } }
    ra.bankItems = { { itemID = 2840, count = 7 } }
    rb.bagItems = { { itemID = 2840, count = 4 } }
    rc.mailItems = { { itemID = 2840, count = 9 } }
    local index = Stock.Build(db)
    local holders = Stock.Holders(index, 2840, "a")
    assert_eq(#holders, 4, "one holder per place holding the item")
    assert_eq(holders[1].guid, "a", "holders sorted by guid first")
    assert_eq(holders[1].place, "bags", "bags comes before bank for one guid")
    assert_eq(holders[1].count, 5, "stacks in one place add up")
    assert_eq(holders[1].seen, 1000, "bags seen comes from lastSeen")
    assert_eq(holders[2].guid, "a", "second holder is the same character")
    assert_eq(holders[2].place, "bank", "bank comes after bags")
    assert_eq(holders[2].count, 7, "bank count kept")
    assert_eq(holders[2].seen, 500, "bank seen comes from bankScannedAt")
    assert_eq(holders[3].guid, "b", "third holder is the next guid")
    assert_eq(holders[3].place, "bags", "the next guid starts at bags again")
    assert_eq(holders[3].count, 4, "other character bags count kept")
    assert_eq(holders[3].seen, 1000, "other character bags seen from lastSeen")
    assert_eq(holders[4].guid, "c", "mail holder is the last guid")
    assert_eq(holders[4].place, "mail", "mail comes last in place order")
    assert_eq(holders[4].count, 9, "mail count kept")
    assert_eq(holders[4].seen, 1000, "mail seen comes from lastSeen")
end

function tests.StockBoundToAnotherIsNotMaterial(_, assert_eq)
    local _, Stock = loadStock()
    local db = { characters = { a = record(1000, 500), b = record(1000, 500) } }
    -- One bound and one unbound stack on another character: only the
    -- unbound copies are material for a viewer elsewhere.
    db.characters.b.bagItems = {
        { itemID = 2840, count = 4, isBound = true },
        { itemID = 2840, count = 6, isBound = false },
    }
    local index = Stock.Build(db)
    local forA = Stock.Holders(index, 2840, "a")
    assert_eq(#forA, 1, "a bound stack on another character gives no holder")
    assert_eq(forA[1].guid, "b", "the unbound copies still come from b")
    assert_eq(forA[1].count, 6, "only the unbound copies count for viewer a")
    local forB = Stock.Holders(index, 2840, "b")
    assert_eq(#forB, 1, "the owner still gets one holder entry")
    assert_eq(forB[1].count, 10, "every copy counts for the owning viewer")
end

function tests.StockWornGearNotCounted(_, assert_eq)
    local _, Stock = loadStock()
    local db = { characters = { a = record(1000, 500) } }
    -- Worn gear sits in its own field and never joins the stash index.
    db.characters.a.equipped = { { itemID = 2840, count = 1 } }
    local index = Stock.Build(db)
    assert_eq(#Stock.Holders(index, 2840, "a"), 0, "worn gear gives no holder")
    assert_eq(Stock.TotalCount(index, 2840, "a"), 0, "worn gear adds no count")
end

function tests.StockDamagedEntriesSkipped(_, assert_eq)
    local _, Stock = loadStock()
    -- Every damaged shape a save can hold: junk entries inside a list, a
    -- record that is not a table, a guid that is not a string, a list
    -- field that is not a table. All collapse to nothing, not errors.
    local db = {
        characters = {
            g1 = record(1000, 500),
            g2 = "not a record",
            [5] = record(1000, 500),
            g3 = { bagItems = "oops" },
        },
    }
    db.characters.g1.bagItems = {
        "junk",
        {},
        { itemID = "x", count = 1 },
        { itemID = 5, count = 0 },
        { itemID = -1, count = 2 },
        { itemID = 7, count = math.huge },
        { itemID = 9, count = 3 },
    }
    local index = Stock.Build(db)
    local found = Stock.Holders(index, 9, "g1")
    assert_eq(#found, 1, "the one well formed entry is kept")
    assert_eq(found[1].guid, "g1", "the kept entry sits on its character")
    assert_eq(found[1].count, 3, "the kept entry keeps its count")
    assert_eq(Stock.TotalCount(index, 5, "g1"), 0, "a zero count is skipped")
    assert_eq(Stock.TotalCount(index, -1, "g1"), 0, "a bad item id is skipped")
    assert_eq(Stock.TotalCount(index, 7, "g1"), 0, "an infinite count is skipped")
    assert_eq(Stock.TotalCount(index, 2840, "g1"), 0, "unknown items find nothing")
end

function tests.StockBankRule(_, assert_eq)
    local _, Stock = loadStock()
    local db = { characters = { a = record(1000, 500), b = record(1000, 500) } }
    -- A non empty flat bank list wins over the tabs, whatever the tabs hold.
    db.characters.a.bankItems = { { itemID = 1, count = 2 } }
    db.characters.a.bankTabs = { [5] = { items = { { itemID = 1, count = 3 } } } }
    -- An empty flat list lets the tabs contribute in ascending bagID order.
    db.characters.b.bankItems = {}
    db.characters.b.bankTabs = {
        [6] = { items = { { itemID = 1, count = 2 } } },
        [5] = { items = { { itemID = 1, count = 3 } } },
        junk = 5,
        [7] = "x",
    }
    local index = Stock.Build(db)
    -- Both characters hold item 1 in the bank, so the reads below pick
    -- the entries of the guid under test instead of the whole list.
    local bankA, countA = bankOf(Stock.Holders(index, 1, "a"), "a")
    assert_eq(countA, 1, "the flat list alone holds the bank items")
    assert_eq(bankA.place, "bank", "the flat list counts as bank")
    assert_eq(bankA.count, 2, "tab items are ignored when the flat list wins")
    local bankB, countB = bankOf(Stock.Holders(index, 1, "b"), "b")
    assert_eq(countB, 1, "tab stacks merge into one bank entry")
    assert_eq(bankB.count, 5, "tabs add up across bag ids")
end

function tests.StockMailCounted(_, assert_eq)
    local _, Stock = loadStock()
    local db = { characters = { a = record(1000, 500) } }
    db.characters.a.mailItems = { { itemID = 2840, count = 2 } }
    local index = Stock.Build(db)
    local holders = Stock.Holders(index, 2840, "a")
    assert_eq(#holders, 1, "mail entries reach the index")
    assert_eq(holders[1].place, "mail", "the entry is tagged as mail")
    assert_eq(holders[1].count, 2, "mail count kept")
end

function tests.StockBagAndTotalCounts(_, assert_eq)
    local _, Stock = loadStock()
    local db = { characters = { a = record(1000, 500), b = record(1000, 500) } }
    db.characters.a.bagItems = { { itemID = 2840, count = 2 } }
    db.characters.a.bankItems = { { itemID = 2840, count = 5 } }
    db.characters.a.mailItems = { { itemID = 2840, count = 3 } }
    db.characters.b.bagItems = { { itemID = 2840, count = 4 } }
    local index = Stock.Build(db)
    assert_eq(Stock.BagCount(index, 2840, "a"), 2, "bag count covers bags only")
    assert_eq(Stock.TotalCount(index, 2840, "a"), 14,
        "total adds bank, mail and usable copies elsewhere")
end

function tests.StockCrafts(_, assert_eq)
    local _, Stock = loadStock()
    local reagents = { { id = 1, qty = 2 }, { id = 2, qty = 3 } }
    assert_eq(Stock.Crafts(reagents, function(id)
        if id == 1 then return 10 end
        return 7
    end), 2, "the scarce reagent limits the crafts")
    assert_eq(Stock.Crafts(reagents, function(id)
        if id == 1 then return 10 end
        return nil
    end), 0, "a missing count blocks all crafts")
    assert_eq(Stock.Crafts(nil, function() return 10 end), nil,
        "no reagent list means unknown")
    assert_eq(Stock.Crafts({}, function() return 10 end), nil,
        "an empty reagent list means unknown")
    assert_eq(Stock.Crafts({ { id = 1 } }, function() return 10 end), nil,
        "a reagent without qty means unknown")
    assert_eq(Stock.Crafts({ { id = 1, qty = 0 } }, function() return 10 end), nil,
        "a zero qty means unknown")
    assert_eq(Stock.Crafts({ "x" }, function() return 10 end), nil,
        "a reagent that is not a table means unknown")
end

function tests.StockCraftsPoolsRepeatedItem(_, assert_eq)
    local _, Stock = loadStock()
    -- The same item in two slots pools its demand: two copies of a
    -- reagent listed twice need four copies, not two.
    local doubled = { { id = 1, qty = 2 }, { id = 1, qty = 2 } }
    assert_eq(Stock.Crafts(doubled, function(id)
        if id == 1 then return 3 end
        return 0
    end), 0, "two slots of one item pool their demand")
    assert_eq(Stock.Crafts(doubled, function(id)
        if id == 1 then return 4 end
        return 0
    end), 1, "enough copies satisfy both slots together")
    -- A mixed list keeps distinct ids apart while pooling repeats.
    local mixed = { { id = 1, qty = 2 }, { id = 2, qty = 1 }, { id = 1, qty = 1 } }
    assert_eq(Stock.Crafts(mixed, function(id)
        if id == 1 then return 6 end
        if id == 2 then return 5 end
        return 0
    end), 2, "repeats pool while other ids stay separate")
end

function tests.StockKnownCharacters(_, assert_eq)
    local _, Stock = loadStock()
    -- A character with a bag-scanned record counts as known even when
    -- it holds nothing at all.
    local db = { characters = { a = record(1000, 500), b = "not a record" } }
    local index = Stock.Build(db)
    assert_eq(Stock.Known(index, "a"), true,
        "a character with a record is known without any items")
    assert_eq(Stock.Known(index, "b"), false,
        "a guid whose record is not a table is not known")
    assert_eq(Stock.Known(index, "zzz"), false,
        "an unknown guid is not known")
    assert_eq(Stock.Known(nil, "a"), false,
        "a nil index is not known")
end

function tests.StockKnownNeedsABagList(_, assert_eq)
    local _, Stock = loadStock()
    -- A record with no bag list was never bag-scanned, so its bags are
    -- unknown, not empty; only a record with a bag list counts as known.
    local db = { characters = {
        unscanned = { lastSeen = 1 },
        scanned = { lastSeen = 1, bagItems = {} },
    } }
    local index = Stock.Build(db)
    assert_eq(Stock.Known(index, "unscanned"), false,
        "a record without a bag list is not known")
    assert_eq(Stock.Known(index, "scanned"), true,
        "a record with a bag list is known even when it is empty")
end

function tests.StockGetBuildsOncePerData(_, assert_eq)
    local _, Stock = loadStock()
    local db = { characters = { a = record(1000, 500) } }
    db.characters.a.bagItems = { { itemID = 2840, count = 1 } }
    db.characters.a.mailItems = { { itemID = 3000, count = 1 } }
    assert_eq(Stock.builds, 0, "the build counter starts at zero")
    local first = Stock.Get(db)
    assert_eq(Stock.builds, 1, "the first Get builds once")
    for _ = 1, 600 do
        Stock.Get(db)
    end
    assert_eq(Stock.builds, 1, "unchanged data reuses the index")
    assert_eq(Stock.Get(db), first, "the same index table comes back")
    -- A new bag table is a change even with the same shape of content.
    db.characters.a.bagItems = { { itemID = 2841, count = 2 } }
    local second = Stock.Get(db)
    assert_eq(Stock.builds, 2, "a new bag list builds again")
    assert_eq(second ~= first, true, "the rebuilt index is a new table")
    assert_eq(Stock.TotalCount(second, 2841, "a"), 2, "new content shows in the index")
    assert_eq(Stock.TotalCount(second, 2840, "a"), 0, "old content is gone")
    -- A later lastSeen is a change on its own.
    db.characters.a.lastSeen = 1001
    Stock.Get(db)
    assert_eq(Stock.builds, 3, "a changed lastSeen builds again")
    -- Appending in place changes the list length without a new table.
    table.insert(db.characters.a.mailItems, { itemID = 3001, count = 1 })
    Stock.Get(db)
    assert_eq(Stock.builds, 4, "a longer mail list builds again")
    -- Anything that is not saved data builds nothing at all.
    assert_eq(Stock.Get(nil), nil, "no db gives no index")
    assert_eq(Stock.Get("x"), nil, "a string db gives no index")
    assert_eq(Stock.Get({}), nil, "a db without characters gives no index")
    assert_eq(Stock.builds, 4, "invalid db values never build")
end

function tests.StockIndexStaysSeparateFromUI(_, assert_eq)
    local ns2, _ = loadStock()
    -- The module stays a pure data layer, so its surface is exactly the
    -- names the index API needs, nothing UI related.
    local wanted = {
        Build = true, Get = true, Holders = true, BagCount = true,
        TotalCount = true, Crafts = true, Known = true, builds = true,
        Recorded = true, Guids = true, Counts = true, Held = true,
        Memo = true,
    }
    local seen = {}
    for name in pairs(ns2.Stock) do
        seen[name] = true
    end
    for name in pairs(wanted) do
        assert_eq(seen[name], true, "the module exposes " .. name)
        seen[name] = nil
    end
    local extra = next(seen)
    assert_eq(extra, nil, "the module exposes nothing else")
end

function tests.StockHeldIsBagsPlusBankOfOneCharacter(_, assert_eq)
    local _, Stock = loadStock()
    local db = {
        characters = {
            G1 = {
                bagItems = { { itemID = 100, count = 3 } },
                bankItems = { { itemID = 100, count = 2 }, { itemID = 200, count = 5 } },
                mailItems = { { itemID = 100, count = 9 }, { itemID = 300, count = 4 } },
                bankScannedAt = 5,
            },
            G2 = { bagItems = { { itemID = 100, count = 7 } } },
        },
    }
    local index = Stock.Build(db)
    assert_eq(Stock.Held(index, "G1")[100], 5,
        "held adds bags and bank of one character, not mail")
    assert_eq(Stock.Held(index, "G1")[200], 5, "held counts bank items")
    assert_eq(Stock.Held(index, "G1")[300], nil,
        "mail only items are not held")
    assert_eq(Stock.Held(index, "G2")[100], 7, "held is per character")
    assert_eq(next(Stock.Held(index, "nobody")), nil,
        "an unknown guid gives an empty table")
    assert_eq(next(Stock.Held(nil, "G1")), nil,
        "a nil index gives an empty table")
    assert_eq(next(Stock.Held(index, nil)), nil,
        "a nil guid gives an empty table")
end

return tests
