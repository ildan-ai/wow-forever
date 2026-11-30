local ns = ...

local Tooltip = ns.Tooltip
if not Tooltip then
    local chunk = loadfile("MehloBags/Tooltip.lua")
    assert(chunk, "cannot load MehloBags/Tooltip.lua")
    chunk("MehloBags", ns)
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
    assert_eq(lines[1].right, "7 (bags 7)", "single nonzero part still names the place")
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
    assert_eq(lines[2].right, "1 (equipped 1)", "single equipped part names the place")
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

local function testThousandsSeparator(ns, assert_eq)
    local previous = _G.BreakUpLargeNumbers
    _G.BreakUpLargeNumbers = function(value)
        local formatted = tostring(value)
        local reversed = formatted:reverse()
        local grouped = reversed:gsub("(%d%d%d)", "%1,")
        grouped = grouped:reverse():gsub("^,", "")
        return grouped
    end
    local db = {
        version = 1,
        characters = {
            ["guid-mage"] = {
                name = "Bella", class = "MAGE", money = 0, lastSeen = 1,
                bags = { [2320] = 1113 },
                bank = { [2320] = 40 },
            },
        },
    }
    local lines = Tooltip.Lines(db, 2320, stubColorOf)
    assert_eq(#lines, 1, "one holder, no total line")
    assert_eq(lines[1].right, "1,153 (bags 1,113, bank 40)", "per-place and character totals use the separator")
    if previous then
        _G.BreakUpLargeNumbers = previous
    else
        _G.BreakUpLargeNumbers = nil
    end
end

local function testPlainWithoutSeparatorFunction(ns, assert_eq)
    local previous = _G.BreakUpLargeNumbers
    _G.BreakUpLargeNumbers = nil
    local db = {
        version = 1,
        characters = {
            ["guid-mage"] = {
                name = "Bella", class = "MAGE", money = 0, lastSeen = 1,
                bags = { [2320] = 1113 },
                bank = { [2320] = 40 },
            },
        },
    }
    local lines = Tooltip.Lines(db, 2320, stubColorOf)
    assert_eq(#lines, 1, "one holder, no total line")
    assert_eq(lines[1].right, "1153 (bags 1113, bank 40)", "counts stay plain without the global")
    if previous then
        _G.BreakUpLargeNumbers = previous
    else
        _G.BreakUpLargeNumbers = nil
    end
end

local function testTotalLineSeparated(ns, assert_eq)
    local previous = _G.BreakUpLargeNumbers
    _G.BreakUpLargeNumbers = function(value)
        if value < 1000 then
            return tostring(value)
        end
        local formatted = tostring(value)
        local reversed = formatted:reverse()
        local grouped = reversed:gsub("(%d%d%d)", "%1,")
        grouped = grouped:reverse():gsub("^,", "")
        return grouped
    end
    local db = {
        version = 1,
        characters = {
            ["guid-mage"] = {
                name = "Bella", class = "MAGE", money = 0, lastSeen = 2,
                bags = { [2320] = 1113 },
            },
            ["guid-priest"] = {
                name = "Nyx", class = "PRIEST", money = 0, lastSeen = 1,
                bags = { [2320] = 1087 },
            },
        },
    }
    local lines = Tooltip.Lines(db, 2320, stubColorOf)
    assert_eq(#lines, 3, "two holders plus a total line")
    assert_eq(lines[3].left, "Total", "total line label")
    assert_eq(lines[3].right, "2,200", "grand total uses the separator")
    assert_eq(lines[1].right, "1,113 (bags 1,113)", "holder line uses the separator")
    _G.BreakUpLargeNumbers = previous
end

local function testNoMehloPrefix(ns, assert_eq)
    local lines = Tooltip.Lines(makeDB(), 2320, stubColorOf)
    for index, line in ipairs(lines) do
        assert_eq(line.left:sub(1, 5) ~= "Mehlo", true, "line " .. index .. " left has no Mehlo prefix")
        assert_eq(line.right:sub(1, 5) ~= "Mehlo", true, "line " .. index .. " right has no Mehlo prefix")
    end
end

return {
    Breakdown = testBreakdownWithSeveralParts,
    SinglePart = testSinglePartHasNoParentheses,
    TotalLine = testTotalLineOnlyWithTwoHolders,
    TotalSeparated = testTotalLineSeparated,
    Empty = testEmptyWhenNobodyHolds,
    Colors = testClassColorAndWhiteFallback,
    ThousandsSeparator = testThousandsSeparator,
    PlainWithoutSeparatorFunction = testPlainWithoutSeparatorFunction,
    NoMehloPrefix = testNoMehloPrefix,
}
