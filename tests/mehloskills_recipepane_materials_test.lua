local ns = ...

-- The recipe pane's materials section: the per reagent color lines, the
-- holder lines under them, the Made by line, and how often the bag
-- index is rebuilt. Stock.lua exists; Knowers.lua and RecipePane.lua do
-- not yet, so every test fails until they land.

-- One shared ns2 per test, so Stock, Knowers and RecipePane share
-- module state and Stock.builds counts only this test's own builds.
local function loadAll()
    local ns2 = {}
    for _, name in ipairs({ "Stock", "Knowers", "RecipeMaterials", "RecipePane" }) do
        local chunk = loadfile("MehloSkills/" .. name .. ".lua")
        assert(chunk, "cannot load MehloSkills/" .. name .. ".lua")
        chunk("MehloSkills", ns2)
    end
    assert(type(ns2.RecipePane) == "table", "a module did not define ns.<Name>")
    return ns2
end

-- A bag record with every list field present and empty, so a test
-- only fills in the places it cares about.
local function record()
    return { lastSeen = 1000, bankScannedAt = 500, bagItems = {},
        bankItems = {}, bankTabs = {}, mailItems = {}, equipped = {} }
end

-- Build a bags db and a skills db for a fixed list of characters. The
-- list order keeps the viewed character easy to pick out in tests.
local function makeDBs(members)
    local bagsDB = { characters = {} }
    local skillsDB = { characters = {} }
    for _, m in ipairs(members) do
        local rec = record()
        rec.bagItems = m.bags or {}
        bagsDB.characters[m.guid] = rec
        skillsDB.characters[m.guid] = {
            name = m.name,
            professions = { Mining = { recipes = m.recipes or {} } },
        }
    end
    return bagsDB, skillsDB
end

-- A learned recipe with an output item and a reagent list.
local function recipe(r)
    return { name = "Copper Bar", learned = true, out = 100, diff = 1, r = r }
end

-- Item names the api stub knows, by item id; other ids fall back to
-- the Item <id> placeholder inside the module.
local itemNames = { "Ore 1", "Ore 2", "Ore 3", "Ore 4", "Ore 5", "Ore 6" }

-- One Detail call; the nil difficulty stub keeps every difficulty word
-- out of the text so the materials lines stand alone.
local function detail(ns2, bagsDB, skillsDB, r, guid)
    return ns2.RecipePane.Detail({
        recipe = recipe(r), professionName = "Mining", guid = guid,
        profession = { skill = 50, skillAtScan = 50 },
        skillsDB = skillsDB, bagsDB = bagsDB, now = nil,
        difficulty = function() return nil end,
        api = { ItemName = function(id) return itemNames[id] end,
            ItemIcon = function() return nil end },
    })
end

-- Split a description into non blank lines; needles below never match
-- a blank line, and blanks have no length to guard anyway.
local function linesOf(desc)
    local out = {}
    for line in desc:gmatch("[^\n]+") do
        out[#out + 1] = line
    end
    return out
end

-- The first line containing a fragment, or nil when it is absent.
local function findLine(desc, needle)
    for _, line in ipairs(linesOf(desc)) do
        if line:find(needle, 1, true) then return line end
    end
    return nil
end

local tests = {}

function tests.PaneMaterialsColorsAndHolders(_, assert_eq)
    local ns2 = loadAll()
    -- Alpha holds enough of the first reagent in bags, Beta alone
    -- covers the second, and the third is short for everyone; Carol
    -- knows a recipe whose output is the short reagent.
    local bagsDB, skillsDB = makeDBs({
        { guid = "a", name = "Alpha",
          bags = { { itemID = 1, count = 4 }, { itemID = 3, count = 1 } } },
        { guid = "b", name = "Beta",
          bags = { { itemID = 2, count = 3 }, { itemID = 3, count = 1 } } },
        { guid = "c", name = "Carol", bags = {},
          recipes = { { recipeID = 101, learned = true, out = 3 } } },
    })
    local r = { { id = 1, qty = 2 }, { id = 2, qty = 3 }, { id = 3, qty = 3 } }
    local desc = detail(ns2, bagsDB, skillsDB, r, "a").description
    assert_eq(findLine(desc, "Materials:"), "Materials:", "the section opens")
    assert_eq(findLine(desc, "Ore 1 "), "|cff40c040Ore 1 4 / 2|r",
        "enough in own bags is green")
    assert_eq(findLine(desc, "Ore 2 "), "Ore 2 3 / 3",
        "others alone covering it is plain")
    assert_eq(findLine(desc, "Ore 3 "), "|cffff4040Ore 3 2 / 3|r",
        "short overall is red")
    assert_eq(findLine(desc, "Alpha 4 in bags"), "  Alpha 4 in bags",
        "the holder line lists places held")
    assert_eq(findLine(desc, "Beta 3 in bags"), "  Beta 3 in bags",
        "another holder gets its own line")
    assert_eq(findLine(desc, "Alpha 1 in bags; Beta 1 in bags"),
        "  Alpha 1 in bags; Beta 1 in bags",
        "the viewed character comes first, others by name")
    assert_eq(findLine(desc, "Made by Carol"), "  |cff808080Made by Carol|r",
        "a maker of the short reagent is named in grey")
end

function tests.PaneBoundItemNotMaterial(_, assert_eq)
    local ns2 = loadAll()
    -- Beta's only copy of the reagent is soulbound, so for Alpha it is
    -- not material at all: no holder line, no count, no maker.
    local bagsDB, skillsDB = makeDBs({
        { guid = "a", name = "Alpha" },
        { guid = "b", name = "Beta",
          bags = { { itemID = 2, count = 4, isBound = true } } },
    })
    local r = { { id = 2, qty = 2 } }
    local desc = detail(ns2, bagsDB, skillsDB, r, "a").description
    assert_eq(findLine(desc, "Ore 2 "), "|cffff4040Ore 2 0 / 2|r",
        "a bound copy on another character is not material")
    assert_eq(findLine(desc, "Beta"), nil,
        "a bound only holder gives no holder line")
    assert_eq(findLine(desc, "Made by"), nil,
        "nobody makes the reagent, so no maker line")
end

function tests.PaneWornGearNotCounted(_, assert_eq)
    local ns2 = loadAll()
    -- Worn gear sits in the equipped field, which the index never
    -- reads, so the reagent counts as missing entirely.
    local bagsDB, skillsDB = makeDBs({ { guid = "a", name = "Alpha" } })
    bagsDB.characters.a.equipped = { { itemID = 1, count = 5 } }
    local r = { { id = 1, qty = 1 } }
    local desc = detail(ns2, bagsDB, skillsDB, r, "a").description
    assert_eq(findLine(desc, "Ore 1 "), "|cffff4040Ore 1 0 / 1|r",
        "an equipped entry adds no count")
    assert_eq(findLine(desc, "Alpha 5"), nil,
        "worn gear gives no holder line")
end

function tests.PaneSixMaterialsFiveHolders(_, assert_eq)
    local ns2 = loadAll()
    -- Six reagents, each held once by each of five characters, so the
    -- block stays wide: the test guards the line length limit.
    local members = {
        { guid = "a", name = "Alpha" }, { guid = "b", name = "Beta" },
        { guid = "c", name = "Carol" }, { guid = "d", name = "Dave" },
        { guid = "e", name = "Echo" },
    }
    for _, m in ipairs(members) do
        m.bags = {}
        for id = 1, 6 do
            m.bags[id] = { itemID = id, count = 1 }
        end
    end
    local bagsDB, skillsDB = makeDBs(members)
    local r = {}
    for id = 1, 6 do
        r[id] = { id = id, qty = 1 }
    end
    local desc = detail(ns2, bagsDB, skillsDB, r, "a").description
    local materials, nameLines, holderLines = 0, 0, 0
    local firstHolders = nil
    for _, line in ipairs(linesOf(desc)) do
        if #line > 200 then
            assert_eq(#line > 200, false, "no line runs past 200 characters")
        end
        if line == "Materials:" then
            materials = materials + 1
        elseif line:find(" / ", 1, true) then
            nameLines = nameLines + 1
        elseif line:sub(1, 2) == "  " and line:find(" in bags", 1, true) then
            holderLines = holderLines + 1
            for _, name in ipairs({ "Alpha", "Beta", "Carol", "Dave", "Echo" }) do
                assert_eq(line:find(name, 1, true) ~= nil, true,
                    "each holder line lists " .. name)
            end
            if not firstHolders then
                firstHolders = line
            end
        end
    end
    assert_eq(materials, 1, "the section opens exactly once")
    assert_eq(nameLines, 6, "each of the six reagents gets a name line")
    assert_eq(holderLines, 6, "each of the six reagents gets a holder line")
    assert_eq(firstHolders,
        "  Alpha 1 in bags; Beta 1 in bags; Carol 1 in bags"
        .. "; Dave 1 in bags; Echo 1 in bags",
        "the viewed character leads, the rest follow by name")
end

function tests.PaneBuildsStockOnce(_, assert_eq)
    local ns2 = loadAll()
    -- A fresh module starts at zero builds, and two Detail calls over
    -- unchanged bag data must share one built index.
    local bagsDB, skillsDB = makeDBs({
        { guid = "a", name = "Alpha", bags = { { itemID = 1, count = 2 } } },
    })
    local r = { { id = 1, qty = 1 } }
    assert_eq(ns2.Stock.builds, 0, "a fresh module has built nothing")
    detail(ns2, bagsDB, skillsDB, r, "a")
    detail(ns2, bagsDB, skillsDB, r, "a")
    assert_eq(ns2.Stock.builds, 1, "two Detail calls build the index once")
end

-- Characters can share a first name and differ only by surname, so every
-- place that names one must carry both.
function tests.SharedFirstNamesKeepTheirSurnames(_, assert_eq)
    local ns2 = loadAll()
    local bagsDB, skillsDB = makeDBs({
        { guid = "a", name = "Mira", bags = { { itemID = 1, count = 2 } } },
        { guid = "b", name = "Mira", bags = { { itemID = 1, count = 3 } } },
    })
    skillsDB.characters.a.surname = "Ash"
    skillsDB.characters.b.surname = "Birch"
    local d = detail(ns2, bagsDB, skillsDB, { { id = 1, qty = 1 } }, "a")
    assert_eq(d.description:find("  Mira Ash 2 in bags; Mira Birch 3 in bags", 1, true) ~= nil,
        true, "holders are told apart by surname")
    skillsDB.characters.b.surname = ""
    assert_eq(ns2.RecipeMaterials.NameOf({ skillsDB = skillsDB }, "b"), "Mira",
        "an empty surname adds nothing")
end

return tests
