local function makeDB()
    return {
        version = 1,
        characters = {
            ["guid-rogue"] = {
                name = "Sila", class = "ROGUE", money = 150, lastSeen = 100,
                bags = { [2320] = 10 },
                bank = { [2320] = 5 },
                mail = { [2320] = 1 },
                equipped = { [2320] = 2 },
                bagItems = { { itemID = 2320, count = 10, link = "[Linen Cloth]" } },
                bankItems = { { itemID = 2320, count = 5, link = "[Linen Cloth]" } },
                mailItems = { { itemID = 2320, count = 1, link = "[Linen Cloth]" } },
                bankSeen = true,
                mailSeen = true,
            },
            ["guid-mage"] = {
                name = "Bella", class = "MAGE", money = 90, lastSeen = 90,
                bags = { [2320] = 4 },
                bank = { [2320] = 3 },
                bagItems = { { itemID = 2320, count = 4, link = "[Linen Cloth]" } },
                bankItems = { { itemID = 2320, count = 3, link = "[Linen Cloth]" } },
            },
            ["guid-paladin"] = {
                name = "Ada", class = "PALADIN", money = 60, lastSeen = 80,
                bags = { [2320] = 7 },
                bagItems = { { itemID = 2320, count = 7, link = "[Linen Cloth]" } },
            },
            ["guid-priest"] = {
                name = "Nyx", class = "PRIEST", money = 30, lastSeen = 70,
                equipped = { [2320] = 1 },
            },
            ["guid-warrior"] = {
                name = "Korr", class = "WARRIOR", money = 5, lastSeen = 60,
            },
        },
    }
end

local function testCountItem(ns, assert_eq)
    local Data = ns.Data
    local rows, grandTotal = Data.CountItem(makeDB(), 2320)

    assert_eq(#rows, 4, "only characters holding the item are listed")
    assert_eq(grandTotal, 33, "grand total sums every character")

    assert_eq(rows[1].guid, "guid-rogue", "highest total first")
    assert_eq(rows[1].bags, 10, "bags count")
    assert_eq(rows[1].bank, 5, "bank count")
    assert_eq(rows[1].mail, 1, "mail count")
    assert_eq(rows[1].equipped, 2, "equipped count")
    assert_eq(rows[1].total, 18, "total is the slot sum")

    assert_eq(rows[2].guid, "guid-paladin", "ties break by name: Ada")
    assert_eq(rows[2].name, "Ada", "display name used for ordering")
    assert_eq(rows[3].guid, "guid-mage", "ties break by name: Bella")
    assert_eq(rows[3].total, 7, "tied totals")
    assert_eq(rows[4].guid, "guid-priest", "lowest total last")
end

local function testSearch(ns, assert_eq)
    local Data = ns.Data
    local names = {
        [2320] = "Linen Cloth",
        [501] = "A.B. Cog",
        [502] = "100% Wool",
        [504] = "AxB Trap",
    }
    local db = {
        version = 1,
        characters = {
            ["guid-rogue"] = {
                name = "Sila", class = "ROGUE", money = 0, lastSeen = 1,
                bags = { [2320] = 1, [501] = 2 },
                bank = { [502] = 1 },
                mail = { [504] = 1, [999] = 1 },
                bagItems = {
                    { itemID = 2320, count = 1, link = "[Linen Cloth]" },
                    { itemID = 501, count = 2, link = "[A.B. Cog]" },
                },
                bankItems = { { itemID = 502, count = 1, link = "[100% Wool]" } },
                mailItems = {
                    { itemID = 504, count = 1, link = "[AxB Trap]" },
                    { itemID = 999, count = 1, link = "[Mystery Item]" },
                },
            },
        },
    }
    local function nameOf(itemID, link)
        return names[itemID]
    end

    local hits = Data.Search(db, "LINEN", nameOf)
    assert_eq(#hits, 1, "search is case-insensitive")
    assert_eq(hits[1].itemID, 2320, "matched item id")
    assert_eq(hits[1].where, "bags", "slot reported in where")
    assert_eq(hits[1].link, "[Linen Cloth]", "link passed through")
    assert_eq(hits[1].name, "Sila", "character display name")
    assert_eq(hits[1].count, 1, "count is the saved count for that place")

    hits = Data.Search(db, "a.b", nameOf)
    assert_eq(#hits, 1, "'a.b' matches literally, not as a Lua pattern")
    assert_eq(hits[1].itemID, 501, "'a.b' matched A.B. Cog only")
    assert_eq(hits[1].count, 2, "count comes from the saved bags total")

    hits = Data.Search(db, "%", nameOf)
    assert_eq(#hits, 1, "'%' is plain text and does not error as a pattern")
    assert_eq(hits[1].itemID, 502, "'%' matched 100% Wool")
    assert_eq(hits[1].where, "bank", "'%' hit came from bank")
    assert_eq(hits[1].count, 1, "count comes from the saved bank total")

    assert_eq(#Data.Search(db, "zzz", nameOf), 0, "no match yields empty list")
    assert_eq(#Data.Search(db, "", nameOf), 0, "empty text yields empty list")
end

local function testDisplayName(ns, assert_eq)
    local Data = ns.Data
    assert_eq(Data.DisplayName({ name = "Bella", surname = "Stormglen" }),
        "Bella Stormglen", "name plus surname when present")
    assert_eq(Data.DisplayName({ name = "Bella", surname = nil }),
        "Bella", "name only when surname is nil")
    assert_eq(Data.DisplayName({ name = "Bella", surname = "" }),
        "Bella", "empty surname treated as absent")
end

local function testEnsureDB(ns, assert_eq)
    local Data = ns.Data
    local rogue = { name = "Sila", class = "ROGUE", money = 150, lastSeen = 1 }
    local db = { characters = { ["guid-rogue"] = rogue } }

    local fixed = Data.EnsureDB(db)
    assert_eq(fixed == db, true, "EnsureDB repairs in place")
    assert_eq(fixed.characters["guid-rogue"].money, 150, "existing character kept")
    assert_eq(fixed.version, 1, "version filled in")
    assert_eq(type(fixed.characters["guid-rogue"].bags), "table", "missing bags repaired")
    assert_eq(fixed.characters["guid-rogue"].bankSeen, false, "missing flags repaired")

    local fresh = Data.EnsureDB(nil)
    assert_eq(type(fresh), "table", "nil db becomes a table")
    assert_eq(type(fresh.characters), "table", "characters table created")
end

local function testEnsureDBRepairsBankTabs(ns, assert_eq)
    local Data = ns.Data
    local db = {
        characters = {
            ["guid-rogue"] = {
                name = "Sila", class = "ROGUE",
                bankTabs = {
                    [6] = { slots = 2, items = { { itemID = 4306, count = 20, link = "[Silk Cloth]" } } },
                    ["junk"] = "not a tab",
                },
            },
        },
    }

    local fixed = Data.EnsureDB(db)
    local record = fixed.characters["guid-rogue"]
    assert_eq(fixed == db, true, "EnsureDB repairs in place")
    assert_eq(record.name, "Sila", "character not discarded")
    assert_eq(record.bankTabs[6].slots, 2, "valid tab kept")
    assert_eq(#record.bankTabs[6].items, 1, "tab items kept")
    assert_eq(record.bankTabs["junk"], nil, "malformed tab dropped")
    assert_eq(record.bank[4306], 20, "bank counts rebuilt from tabs")
    assert_eq(#record.bankItems, 1, "bank items rebuilt from tabs")
end

local function testEnsureDBKeepsIdentityFields(ns, assert_eq)
    local Data = ns.Data
    local db = {
        characters = {
            ["guid-rogue"] = {
                name = "Sila", class = "ROGUE",
                level = 70, race = "Scourge", className = "Rogue", zone = "Dalaran",
            },
            ["guid-mage"] = {
                name = "Bella", class = "MAGE",
                level = "junk", race = 42, className = true, zone = {},
            },
            ["guid-priest"] = {},
        },
    }

    local fixed = Data.EnsureDB(db)
    local rogue = fixed.characters["guid-rogue"]
    assert_eq(rogue.name, "Sila", "character kept")
    assert_eq(rogue.level, 70, "level kept")
    assert_eq(rogue.race, "Scourge", "race kept")
    assert_eq(rogue.className, "Rogue", "class name kept")
    assert_eq(rogue.zone, "Dalaran", "zone kept")

    local mage = fixed.characters["guid-mage"]
    assert_eq(mage.level, nil, "non numeric level dropped")
    assert_eq(mage.race, nil, "non string race dropped")
    assert_eq(mage.className, nil, "non string class name dropped")
    assert_eq(mage.zone, nil, "non string zone dropped")

    local priest = fixed.characters["guid-priest"]
    assert_eq(priest.name, "Unknown", "record without the new fields survives")
    assert_eq(priest.level, nil, "missing level stays absent")
    assert_eq(priest.race, nil, "missing race stays absent")
    assert_eq(priest.className, nil, "missing class name stays absent")
    assert_eq(priest.zone, nil, "missing zone stays absent")
end

local function testEnsureDBKeepsBagItemGroup(ns, assert_eq)
    local Data = ns.Data
    local db = {
        characters = {
            ["guid-rogue"] = {
                name = "Sila", class = "ROGUE",
                bagItems = {
                    { itemID = 5759, count = 2, link = "[Feather]", group = "reagent" },
                    { itemID = 2320, count = 1, link = "[Linen Cloth]", group = "keyring" },
                },
            },
        },
    }

    local fixed = Data.EnsureDB(db)
    local items = fixed.characters["guid-rogue"].bagItems
    assert_eq(items[1].group, "reagent", "reagent group kept after EnsureDB")
    assert_eq(items[2].group, "keyring", "keyring group kept after EnsureDB")

    -- The login after next sanitizes the already repaired record again.
    Data.EnsureDB(fixed)
    items = fixed.characters["guid-rogue"].bagItems
    assert_eq(items[1].group, "reagent", "reagent group survives a second pass")
    assert_eq(items[2].group, "keyring", "keyring group survives a second pass")
end

local function testEnsureDBFilesUngroupedBagItemsUnderBags(ns, assert_eq)
    local Data = ns.Data
    local db = {
        characters = {
            ["guid-rogue"] = {
                name = "Sila", class = "ROGUE",
                bagItems = {
                    { itemID = 2320, count = 1, link = "[Linen Cloth]" },
                    { itemID = 5759, count = 2, link = "[Feather]", group = 7 },
                    { itemID = 4306, count = 5, link = "[Silk Cloth]", group = "junk" },
                },
                bankTabs = {
                    [6] = { slots = 1, items = { { itemID = 4306, count = 20 } } },
                },
            },
        },
    }

    local fixed = Data.EnsureDB(db)
    local items = fixed.characters["guid-rogue"].bagItems
    assert_eq(items[1].group, "bags", "missing group filed under bags")
    assert_eq(items[2].group, "bags", "non string group replaced with bags")
    assert_eq(items[3].group, "bags", "unknown group name replaced with bags")
    assert_eq(fixed.characters["guid-rogue"].bankTabs[6].items[1].group, nil,
        "bank tab item stays without a group")
end

-- A field added to saved data must survive the load cleanup: the addon
-- already lost the group tag that way once. isBound, bag and slot must
-- come out of EnsureDB intact on valid values and be nil on bad ones.
local function testEnsureDBKeepsBoundBagAndSlot(ns, assert_eq)
    local Data = ns.Data
    local db = {
        characters = {
            ["guid-rogue"] = {
                name = "Sila", class = "ROGUE",
                bagItems = {
                    { itemID = 2320, count = 10, link = "[Linen Cloth]", group = "bags",
                        isBound = true, bag = 0, slot = 1 },
                    { itemID = 13183, count = 1, link = "[Skeleton Key]", group = "keyring",
                        isBound = false, bag = -1, slot = 3 },
                    { itemID = 5759, count = 2, link = "[Feather]", group = "reagent",
                        isBound = "yes", bag = 1.5, slot = "3" },
                },
                bankTabs = {
                    [6] = { slots = 1, items = {
                        { itemID = 4306, count = 20, link = "[Silk Cloth]",
                            isBound = false, bag = 6, slot = 2 },
                    } },
                },
            },
        },
    }

    local fixed = Data.EnsureDB(db)
    local items = fixed.characters["guid-rogue"].bagItems
    assert_eq(items[1].isBound, true, "bound flag kept after EnsureDB")
    assert_eq(items[1].bag, 0, "bag ID kept after EnsureDB")
    assert_eq(items[1].slot, 1, "slot number kept after EnsureDB")
    assert_eq(items[1].group, "bags", "group tag unchanged")
    assert_eq(items[1].count, 10, "existing field unchanged")
    assert_eq(items[1].link, "[Linen Cloth]", "link unchanged")
    assert_eq(items[2].isBound, false, "unbound flag kept after EnsureDB")
    assert_eq(items[2].bag, -1, "keyring bag -1 kept after EnsureDB")
    assert_eq(items[2].slot, 3, "keyring slot kept after EnsureDB")
    assert_eq(items[3].isBound, nil, "non boolean isBound dropped")
    assert_eq(items[3].bag, nil, "non integer bag dropped")
    assert_eq(items[3].slot, nil, "non numeric slot dropped")
    assert_eq(items[3].group, "reagent", "bad values do not lose the group tag")

    local bankItems = fixed.characters["guid-rogue"].bankItems
    assert_eq(#bankItems, 1, "bank items rebuilt from tabs")
    assert_eq(bankItems[1].isBound, false, "bank bound flag kept in rebuilt bankItems")
    assert_eq(bankItems[1].bag, 6, "bank bag ID kept in rebuilt bankItems")
    assert_eq(bankItems[1].slot, 2, "bank slot kept in rebuilt bankItems")

    -- The login after next sanitizes the already repaired record again.
    Data.EnsureDB(fixed)
    items = fixed.characters["guid-rogue"].bagItems
    assert_eq(items[1].isBound, true, "bound flag survives a second pass")
    assert_eq(items[1].bag, 0, "bag ID survives a second pass")
    assert_eq(items[1].slot, 1, "slot number survives a second pass")
    assert_eq(items[2].bag, -1, "keyring bag survives a second pass")
    assert_eq(items[3].isBound, nil, "bad isBound stays dropped on second pass")
    bankItems = fixed.characters["guid-rogue"].bankItems
    assert_eq(bankItems[1].bag, 6, "bank bag ID survives a second pass")
end

-- A field added to saved data must survive an actual save/load round trip,
-- not just an in-place EnsureDB pass: the equipped bags are read into the
-- live table, then the client writes the file and loads it back before the
-- cleanup runs. Each load here goes through a file like the client does.
local function testEnsureDBKeepsBagContainersThroughFileReload(ns, assert_eq)
    local Data = ns.Data
    local reload = loadfile("tests/bags_roundtrip.lua")()
    local db = {
        characters = {
            ["guid-rogue"] = {
                name = "Sila", class = "ROGUE",
                bagContainers = {
                    [0] = { slots = 16 },
                    [1] = { slots = 6, itemID = 4496, link = "[Small Brown Pouch]" },
                },
            },
        },
    }

    Data.EnsureDB(db)
    db = reload(db)
    Data.EnsureDB(db)
    db = reload(db)
    Data.EnsureDB(db)
    local bags = db.characters["guid-rogue"].bagContainers
    assert_eq(bags[0].slots, 16, "backpack size kept through the file reload")
    assert_eq(bags[0].itemID, nil, "backpack stays without an item")
    assert_eq(bags[1].slots, 6, "bag size kept through the file reload")
    assert_eq(bags[1].itemID, 4496, "bag item kept through the file reload")
    assert_eq(bags[1].link, "[Small Brown Pouch]", "bag link kept through the file reload")
end

-- A bag cannot hold 6.5 slots, so the cleanup must reject a non-integer
-- slot count; 1/0 is a number but not an integer either, and a negative
-- size is no size at all.
local function testEnsureDBDropsFractionalBagSizes(ns, assert_eq)
    local Data = ns.Data
    local db = {
        characters = {
            ["guid-rogue"] = {
                name = "Sila", class = "ROGUE",
                bagContainers = {
                    [1] = { slots = 6.5, itemID = 4496 },
                    [2] = { slots = 10 },
                    [3] = { slots = 0.5 },
                    [4] = { slots = 1/0 },
                    [5] = { slots = -4 },
                },
            },
        },
    }

    local fixed = Data.EnsureDB(db)
    local bags = fixed.characters["guid-rogue"].bagContainers
    assert_eq(bags[1], nil, "fractional size dropped")
    assert_eq(bags[3], nil, "half slot size dropped")
    assert_eq(bags[4], nil, "infinite size dropped")
    assert_eq(bags[5], nil, "negative size dropped")
    assert_eq(bags[2].slots, 10, "whole size kept")
end

-- The replace-bags keybind is the player's saved choice: EnsureDB must
-- keep it as it stands and turn a junk value into the off default.
local function testEnsureDBKeepsReplaceBagsField(ns, assert_eq)
    local Data = ns.Data
    local on = Data.EnsureDB({ characters = {}, settings = { replaceBags = true } })
    assert_eq(on.settings.replaceBags, true, "a saved true stays true")
    local junk = Data.EnsureDB({ characters = {}, settings = { replaceBags = "yes" } })
    assert_eq(junk.settings.replaceBags, false, "a non boolean becomes false")
end

local function testTotalMoney(ns, assert_eq)
    local Data = ns.Data
    assert_eq(Data.TotalMoney(makeDB()), 335, "money summed across characters")
    assert_eq(Data.TotalMoney(nil), 0, "nil db yields zero")
end


local function testEnsureDBTurnsEmptySlotsOnOnce(ns, assert_eq)
    local Data = ns.Data
    local old = Data.EnsureDB({ characters = {}, settings = { showEmpty = false } })
    assert_eq(old.settings.showEmpty, true, "a save from before the default is switched on")
    old.settings.showEmpty = false
    Data.EnsureDB(old)
    assert_eq(old.settings.showEmpty, false, "after that the player's off stays off")
    local fresh = Data.EnsureDB(nil)
    assert_eq(fresh.settings.showEmpty, true, "a new save starts with empty slots on")
end

return {
    EnsureDBTurnsEmptySlotsOnOnce = testEnsureDBTurnsEmptySlotsOnOnce,
    CountItem = testCountItem,
    Search = testSearch,
    DisplayName = testDisplayName,
    EnsureDB = testEnsureDB,
    EnsureDBRepairsBankTabs = testEnsureDBRepairsBankTabs,
    EnsureDBKeepsIdentityFields = testEnsureDBKeepsIdentityFields,
    EnsureDBKeepsBagItemGroup = testEnsureDBKeepsBagItemGroup,
    EnsureDBFilesUngroupedBagItemsUnderBags = testEnsureDBFilesUngroupedBagItemsUnderBags,
    EnsureDBKeepsBoundBagAndSlot = testEnsureDBKeepsBoundBagAndSlot,
    EnsureDBKeepsBagContainersThroughFileReload = testEnsureDBKeepsBagContainersThroughFileReload,
    EnsureDBDropsFractionalBagSizes = testEnsureDBDropsFractionalBagSizes,
    EnsureDBKeepsReplaceBagsField = testEnsureDBKeepsReplaceBagsField,
    TotalMoney = testTotalMoney,
}
