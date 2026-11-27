local ns = ...

local Tooltip = ns.Tooltip
if not Tooltip then
    local chunk = loadfile("AltInventory/Tooltip.lua")
    assert(chunk, "cannot load AltInventory/Tooltip.lua")
    chunk("AltInventory", ns)
    Tooltip = ns.Tooltip
end
assert(type(Tooltip) == "table", "Tooltip.lua did not define ns.Tooltip")

-- Color stub: class colors for rogues only, nil elsewhere so the
-- white fallback path is exercised in the same fixture.
local function stubColorOf(token)
    if token == "ROGUE" then
        return 1, 0.8, 0.2
    end
    return nil
end

local function makeDB()
    return {
        version = 1,
        characters = {
            ["guid-rogue"] = {
                name = "Sila", class = "ROGUE", money = 0, lastSeen = 4,
                bags = { [2320] = 10 },
                bank = { [2320] = 5 },
                bagItems = { { itemID = 2320, count = 10, link = "[Linen Cloth]" } },
                bankItems = { { itemID = 2320, count = 5, link = "[Linen Cloth]" } },
            },
            ["guid-mage"] = {
                name = "Bella", class = "MAGE", money = 0, lastSeen = 3,
                bags = { [2320] = 4 },
                bank = { [2320] = 3 },
                bagItems = { { itemID = 2320, count = 4, link = "[Linen Cloth]" } },
                bankItems = { { itemID = 2320, count = 3, link = "[Linen Cloth]" } },
            },
            ["guid-paladin"] = {
                name = "Ada", class = "PALADIN", money = 0, lastSeen = 2,
                bags = { [2320] = 7 },
                bagItems = { { itemID = 2320, count = 7, link = "[Linen Cloth]" } },
            },
            ["guid-priest"] = {
                name = "Nyx", class = "PRIEST", money = 0, lastSeen = 1,
                equipped = { [2320] = 1 },
            },
            ["guid-warrior"] = {
                name = "Korr", class = "WARRIOR", money = 0, lastSeen = 1,
            },
        },
    }
end

local function testBreakdownWithSeveralParts(ns, assert_eq)
    local lines = Tooltip.Lines(makeDB(), 2320, stubColorOf)
    -- Rogue 15, mage 7, paladin 7, priest 1, then the grand total.
    assert_eq(#lines, 5, "one line per holder plus total")
    assert_eq(lines[1].left, "Sila", "highest total first")
    assert_eq(lines[1].right, "15 (bags 10, bank 5)", "nonzero parts in slot order")
    assert_eq(lines[3].right, "7 (bags 4, bank 3)", "mage breakdown")
end

local function testSinglePartHasNoParentheses(ns, assert_eq)
    local db = {
        version = 1,
        characters = {
            ["guid-paladin"] = {
                name = "Ada", class = "PALADIN", money = 0, lastSeen = 1,
                bags = { [2320] = 7 },
            },
        },
    }
    local lines = Tooltip.Lines(db, 2320, stubColorOf)
    assert_eq(#lines, 1, "one holder, no total line")
    assert_eq(lines[1].right, "7", "single nonzero part is just the total")
end

local function testTotalLineOnlyWithTwoHolders(ns, assert_eq)
    local db = {
        version = 1,
        characters = {
            ["guid-mage"] = {
                name = "Bella", class = "MAGE", money = 0, lastSeen = 1,
                bags = { [2320] = 4 },
                bank = { [2320] = 3 },
            },
            ["guid-priest"] = {
                name = "Nyx", class = "PRIEST", money = 0, lastSeen = 1,
                equipped = { [2320] = 1 },
            },
        },
    }
    local lines = Tooltip.Lines(db, 2320, stubColorOf)
    assert_eq(#lines, 3, "two holders plus a total line")
    assert_eq(lines[2].right, "1", "single equipped part has no parentheses")
    assert_eq(lines[3].left, "Total", "total line label")
    assert_eq(lines[3].right, "8", "grand total from every holder")

    local solo = {
        version = 1,
        characters = {
            ["guid-mage"] = db.characters["guid-mage"],
        },
    }
    local soloLines = Tooltip.Lines(solo, 2320, stubColorOf)
    assert_eq(#soloLines, 1, "single holder gets no total line")
end

local function testEmptyWhenNobodyHolds(ns, assert_eq)
    local db = {
        version = 1,
        characters = {
            ["guid-warrior"] = {
                name = "Korr", class = "WARRIOR", money = 0, lastSeen = 1,
            },
        },
    }
    assert_eq(#Tooltip.Lines(db, 2320, stubColorOf), 0, "no holder yields empty list")
    assert_eq(#Tooltip.Lines(nil, 2320, stubColorOf), 0, "nil db yields empty list")
end

local function testClassColorAndWhiteFallback(ns, assert_eq)
    local lines = Tooltip.Lines(makeDB(), 2320, stubColorOf)
    assert_eq(lines[1].r, 1, "rogue red")
    assert_eq(lines[1].g, 0.8, "rogue green")
    assert_eq(lines[1].b, 0.2, "rogue blue")

    -- Bella is a mage, the stub returns nil for MAGE: white fallback.
    local mageIndex = nil
    for index, line in ipairs(lines) do
        if line.left == "Bella" then
            mageIndex = index
        end
    end
    assert_eq(mageIndex ~= nil, true, "mage line present")
    assert_eq(lines[mageIndex].r, 1, "nil color falls back to white red")
    assert_eq(lines[mageIndex].g, 1, "nil color falls back to white green")
    assert_eq(lines[mageIndex].b, 1, "nil color falls back to white blue")
end

return {
    Breakdown = testBreakdownWithSeveralParts,
    SinglePart = testSinglePartHasNoParentheses,
    TotalLine = testTotalLineOnlyWithTwoHolders,
    Empty = testEmptyWhenNobodyHolds,
    Colors = testClassColorAndWhiteFallback,
}
