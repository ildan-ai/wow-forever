local _ = ...

-- Saved-data tests for MehloGear/StashData.lua: holdings read out of the
-- bag addon's characters, recipes read out of the skills addon's
-- characters, and the cheap change marker built from both.

local gearNs = {}
local chunk = loadfile("MehloGear/StashData.lua")
assert(chunk, "cannot load MehloGear/StashData.lua")
chunk("MehloGear", gearNs)
local StashData = gearNs.StashData

local tests = {}

-- Helper: a well formed item with every field the saved shape carries.
local function item(id, count, link, isBound)
    return { itemID = id, count = count, link = link, isBound = isBound, bag = 1, slot = 1, group = "g" }
end

-- 1. Holdings reads bag items then bank items, with place tags and all
-- scalar fields, across two characters.
function tests.HoldingsBagsThenBank(_, assert_eq)
    local bags = {
        characters = {
            ["AAA"] = {
                lastSeen = 50,
                bagItems = { item(101, 2, "[A]", true), item(102, 1, nil, false) },
                bankItems = { item(103, 3, "[C]", nil) },
            },
            ["BBB"] = {
                lastSeen = 0,
                bagItems = {},
                bankItems = { item(201, 1, "[D]", nil) },
            },
        },
    }
    local out = StashData.Holdings(bags)
    local a = out["AAA"]
    assert_eq(a.lastSeen, 50, "first char lastSeen kept")
    assert_eq(#a.items, 3, "first char has three items")
    assert_eq(a.items[1].itemID, 101, "first item id")
    assert_eq(a.items[1].place, "bags", "first item from bags")
    assert_eq(a.items[1].count, 2, "first item count")
    assert_eq(a.items[1].link, "[A]", "first item link")
    assert_eq(a.items[1].isBound, true, "first item bound true")
    assert_eq(a.items[2].itemID, 102, "second item id")
    assert_eq(a.items[2].isBound, false, "false bound stays false")
    assert_eq(a.items[2].link, nil, "missing link stays nil")
    assert_eq(a.items[3].itemID, 103, "third item id")
    assert_eq(a.items[3].place, "bank", "third item from bank")
    assert_eq(a.items[3].isBound, nil, "nil bound stays nil")
    local b = out["BBB"]
    assert_eq(b.lastSeen, nil, "zero lastSeen becomes nil")
    assert_eq(b.items[1].itemID, 201, "second char bank item kept")
    assert_eq(#b.items, 1, "second char has one item")
end

-- 2. Junk list entries, junk records and junk keys are skipped; the one
-- good entry in the same list survives.
function tests.HoldingsJunkDropped(_, assert_eq)
    local bags = {
        characters = {
            [5] = { lastSeen = 1, bagItems = { item(9, 1, nil, nil) } }, -- non-string key
            ["bad"] = "not a record", -- non-table record
            ["ok"] = {
                lastSeen = 10,
                bagItems = {
                    "x", -- not a table
                    {}, -- itemID missing
                    { itemID = 0, count = 1, bag = 1, slot = 1, group = "g" }, -- itemID 0
                    { itemID = 5, count = 0, bag = 1, slot = 1, group = "g" }, -- count 0
                    { itemID = 5, bag = 1, slot = 1, group = "g" }, -- count missing
                    { itemID = 5, count = 0.5, bag = 1, slot = 1, group = "g" }, -- below 1
                    item(7, 2, nil, nil), -- the good one
                },
                bankItems = {},
            },
        },
    }
    local out = StashData.Holdings(bags)
    assert_eq(out[5], nil, "non-string guid dropped")
    assert_eq(out["bad"], nil, "non-table record dropped")
    local ok = out["ok"]
    assert_eq(ok ~= nil, true, "good record kept")
    assert_eq(#ok.items, 1, "only the good entry survives")
    assert_eq(ok.items[1].itemID, 7, "survivor is the good item")
    assert_eq(ok.items[1].count, 2, "survivor count")
end

-- 3. Bank items fall back to bankTabs walked in ascending bagID order,
-- and bankItems wins when it has entries.
function tests.HoldingsBankTabsFallback(_, assert_eq)
    local bags = {
        characters = {
            ["TAB"] = {
                lastSeen = 1,
                bagItems = {},
                bankTabs = {
                    [7] = { slots = 1, items = { item(701, 1, nil, nil) } },
                    [5] = { slots = 2, items = { item(501, 1, nil, nil), item(502, 1, nil, nil) } },
                    [6] = { slots = 1, items = { item(601, 1, nil, nil) } },
                },
            },
            ["BOTH"] = {
                lastSeen = 1,
                bagItems = {},
                bankItems = { item(901, 1, nil, nil) },
                bankTabs = {
                    [5] = { slots = 1, items = { item(501, 1, nil, nil) } },
                },
            },
        },
    }
    local out = StashData.Holdings(bags)
    local t = out["TAB"]
    assert_eq(#t.items, 4, "all tab items kept")
    assert_eq(t.items[1].itemID, 501, "bag 5 first")
    assert_eq(t.items[2].itemID, 502, "bag 5 second item")
    assert_eq(t.items[3].itemID, 601, "bag 6 next")
    assert_eq(t.items[4].itemID, 701, "bag 7 last")
    local b = out["BOTH"]
    assert_eq(#b.items, 1, "bankItems wins over tabs")
    assert_eq(b.items[1].itemID, 901, "bankItems entry kept")
end

-- 4. Junk field values collapse to nil; an empty character still shows
-- up with an empty items list.
function tests.HoldingsFieldCoercion(_, assert_eq)
    local bags = {
        characters = {
            ["JUNK"] = {
                lastSeen = 0,
                bagItems = {
                    { itemID = 11, count = 1, link = 5, isBound = "yes", bag = 1, slot = 1, group = "g" },
                    { itemID = 12, count = 1, link = nil, isBound = 1, bag = 1, slot = 1, group = "g" },
                },
                bankItems = {},
            },
            ["EMPTY"] = { lastSeen = "x", bagItems = {}, bankItems = {} },
        },
    }
    local out = StashData.Holdings(bags)
    local j = out["JUNK"]
    assert_eq(j.lastSeen, nil, "zero lastSeen becomes nil")
    assert_eq(j.items[1].link, nil, "numeric link becomes nil")
    assert_eq(j.items[1].isBound, nil, "string bound becomes nil")
    assert_eq(j.items[2].isBound, nil, "numeric bound becomes nil")
    local e = out["EMPTY"]
    assert_eq(e.lastSeen, nil, "string lastSeen becomes nil")
    assert_eq(type(e.items), "table", "empty character still gets a table")
    assert_eq(#e.items, 0, "empty character has zero items")
end

-- 5. Unusable inputs give an empty table, never an error.
function tests.HoldingsJunkInput(_, assert_eq)
    local cases = { nil, "x", {}, { characters = "x" } }
    for i = 1, 4 do
        local out = StashData.Holdings(cases[i])
        assert_eq(type(out), "table", "case " .. i .. " gives a table")
        assert_eq(next(out) == nil, true, "case " .. i .. " is empty")
    end
end

-- 6. Recipes keep only learned == true with a positive out item.
function tests.RecipesKept(_, assert_eq)
    local db = {
        characters = {
            ["G"] = {
                professions = {
                    ["Cook"] = {
                        recipes = {
                            { recipeID = 1, name = "good", learned = true, out = 10, r = { { id = 1, qty = 1 } } },
                            { recipeID = 2, name = "unlearned str", learned = "yes", out = 11 },
                            { recipeID = 3, name = "unlearned num", learned = 1, out = 12 },
                            { recipeID = 4, name = "zero out", learned = true, out = 0 },
                            { recipeID = 5, name = "no out", learned = true },
                            { recipeID = 6, name = "no reagents", learned = true, out = 13 },
                        },
                    },
                },
            },
        },
    }
    local out = StashData.Recipes(db)
    local list = out["G"]
    assert_eq(#list, 2, "two recipes kept")
    assert_eq(list[1].out, 10, "first kept out")
    assert_eq(list[2].out, 13, "second kept out")
end

-- 7. Reagents are copied as id/qty pairs; one bad entry anywhere makes
-- the whole reagent list nil while the recipe itself stays counted.
function tests.RecipesReagentsChecked(_, assert_eq)
    local db = {
        characters = {
            ["G"] = {
                professions = {
                    ["Cook"] = {
                        recipes = {
                            { learned = true, out = 1, r = { { id = 1, qty = 2 }, { id = 2, qty = 3 } } },
                            { learned = true, out = 2, r = { { id = 1, qty = 0 } } },
                            { learned = true, out = 3, r = { { id = 1, qty = 1.5 } } },
                            { learned = true, out = 4, r = { { qty = 2 } } },
                            { learned = true, out = 5, r = { "x" } },
                            { learned = true, out = 6, r = {} },
                        },
                    },
                },
            },
        },
    }
    local list = StashData.Recipes(db)["G"]
    assert_eq(#list, 6, "every recipe still counts")
    assert_eq(list[1].reagents ~= nil, true, "good reagents kept")
    assert_eq(list[1].reagents[1].id, 1, "first reagent id")
    assert_eq(list[1].reagents[1].qty, 2, "first reagent qty")
    assert_eq(list[1].reagents[2].id, 2, "second reagent id")
    assert_eq(list[1].reagents[2].qty, 3, "second reagent qty")
    for i = 2, 6 do
        assert_eq(list[i].reagents, nil, "bad reagents case " .. i .. " dropped")
    end
end

-- 8. One entry per out across professions: the alphabetically first
-- profession is walked first and its reagents win.
function tests.RecipesDedupeByOut(_, assert_eq)
    local db = {
        characters = {
            ["G"] = {
                professions = {
                    ["Tailoring"] = { recipes = { { learned = true, out = 500, r = { { id = 9, qty = 1 } } } } },
                    ["Leatherworking"] = { recipes = { { learned = true, out = 500, r = { { id = 7, qty = 2 } } } } },
                },
            },
        },
    }
    local list = StashData.Recipes(db)["G"]
    assert_eq(#list, 1, "exactly one entry for out 500")
    assert_eq(list[1].out, 500, "out kept")
    assert_eq(list[1].reagents[1].id, 7, "Leatherworking walked first, its reagent wins")
    assert_eq(list[1].reagents[1].qty, 2, "winning reagent qty")
end

-- 9. Characters without counted recipes or with unusable professions
-- are left out; unusable inputs give an empty table.
function tests.RecipesJunkInput(_, assert_eq)
    local db = {
        characters = {
            ["none"] = { professions = { ["Cook"] = { recipes = { { learned = true, out = 0 } } } } },
            ["badprof"] = { professions = "x" },
            ["good"] = { professions = { ["Cook"] = { recipes = { { learned = true, out = 3 } } } } },
        },
    }
    local out = StashData.Recipes(db)
    assert_eq(out["none"], nil, "no counted recipes left out")
    assert_eq(out["badprof"], nil, "non-table professions left out")
    assert_eq(out["good"] ~= nil, true, "good character kept")

    local cases = { nil, "x", {} }
    for i = 1, 3 do
        local empty = StashData.Recipes(cases[i])
        assert_eq(type(empty), "table", "case " .. i .. " gives a table")
        assert_eq(next(empty) == nil, true, "case " .. i .. " is empty")
    end
end

-- 10. The marker matches the worked example, is "b:|s:" for nils, and
-- reacts to each kind of change; characters sort by guid.
function tests.MarkerShapeAndChanges(_, assert_eq)
    local function baseBags()
        return {
            characters = {
                ["G1"] = {
                    lastSeen = 100,
                    bagItems = { { itemID = 1, count = 1 }, { itemID = 2, count = 1 } },
                    bankItems = { { itemID = 3, count = 1 } },
                },
            },
        }
    end
    local function baseSkills()
        return {
            characters = {
                ["G1"] = {
                    professions = {
                        ["Leatherworking"] = { recipesSeen = 5, recipes = { {}, {}, {} } },
                    },
                },
            },
        }
    end
    assert_eq(StashData.Marker(baseBags(), baseSkills()), "b:G1=100/2/1|s:G1=Leatherworking:5:3", "worked example")
    assert_eq(StashData.Marker(nil, nil), "b:|s:", "nil dbs give bare marker")

    local bags = baseBags()
    local skills = baseSkills()
    local base = StashData.Marker(bags, skills)

    local changed = baseBags()
    changed.characters.G1.lastSeen = 200
    assert_eq(StashData.Marker(changed, skills) ~= base, true, "lastSeen change moves the marker")

    changed = baseBags()
    changed.characters.G1.bankItems[2] = { itemID = 4, count = 1 }
    assert_eq(StashData.Marker(changed, skills) ~= base, true, "new bank item moves the marker")

    changed = baseSkills()
    changed.characters.G1.professions.Leatherworking.recipes[4] = {}
    assert_eq(StashData.Marker(bags, changed) ~= base, true, "new recipe moves the marker")

    changed = baseSkills()
    changed.characters.G1.professions.Leatherworking.recipesSeen = 6
    assert_eq(StashData.Marker(bags, changed) ~= base, true, "recipesSeen change moves the marker")

    local ordered = {
        characters = {
            ["B2"] = { lastSeen = 2, bagItems = {}, bankItems = { { itemID = 1, count = 1 } } },
            ["A1"] = { lastSeen = 1, bagItems = { { itemID = 1, count = 1 } }, bankItems = {} },
            ["C3"] = { lastSeen = "x" },
        },
    }
    assert_eq(StashData.Marker(ordered, nil), "b:A1=1/1/0;B2=2/0/1;C3=0/0/0|s:", "guids ascending, junk lastSeen as 0")
end

-- 11. Nothing is written: the inputs come back byte-identical after all
-- three functions ran over them.
function tests.InputsUntouched(_, assert_eq)
    local function ser(v)
        local buf = {}
        local function walk(x, indent)
            if type(x) ~= "table" then
                if type(x) == "string" then
                    buf[#buf + 1] = string.format("%q", x)
                else
                    buf[#buf + 1] = tostring(x)
                end
                return
            end
            local keys = {}
            for k in pairs(x) do
                keys[#keys + 1] = k
            end
            table.sort(keys, function(a, b)
                if type(a) == "number" and type(b) == "number" then
                    return a < b
                end
                return tostring(a) < tostring(b)
            end)
            buf[#buf + 1] = "{"
            for _, k in ipairs(keys) do
                buf[#buf + 1] = indent .. "[" .. tostring(k) .. "]="
                walk(x[k], indent .. " ")
                buf[#buf + 1] = ","
            end
            buf[#buf + 1] = indent .. "}"
        end
        walk(v, " ")
        return table.concat(buf)
    end

    local bags = {
        characters = {
            ["G1"] = {
                lastSeen = 100,
                bagItems = { item(1, 2, "[A]", true), "x", { itemID = 0, count = 1 } },
                bankItems = { item(3, 1, nil, nil) },
                bankTabs = { [5] = { slots = 2, items = { item(5, 1, nil, nil) } } },
            },
        },
    }
    local skills = {
        characters = {
            ["G1"] = {
                professions = {
                    ["Cook"] = { recipesSeen = 5, recipes = { { learned = true, out = 10, r = { { id = 1, qty = 2 } } } } },
                },
            },
        },
    }

    local before = ser(bags) .. "|" .. ser(skills)
    StashData.Holdings(bags)
    StashData.Recipes(skills)
    StashData.Marker(bags, skills)
    local after = ser(bags) .. "|" .. ser(skills)
    assert_eq(after, before, "inputs unchanged after all three calls")
end

-- 12. The marker counts bank items through the same bankTabs fallback
-- Holdings uses, so a tab-only character reacts to added tab items.
function tests.MarkerSeesBankTabs(_, assert_eq)
    local db = {
        characters = {
            ["G1"] = {
                lastSeen = 1,
                bagItems = {},
                bankItems = {},
                bankTabs = {
                    [6] = { items = { { itemID = 5, count = 1 }, { itemID = 6, count = 1 } } },
                },
            },
        },
    }
    local m1 = StashData.Marker(db, nil)
    db.characters.G1.bankTabs[6].items[3] = { itemID = 7, count = 1 }
    local m2 = StashData.Marker(db, nil)
    assert_eq(m1 ~= m2, true, "an added bank tab item moves the marker")
end

function tests.HoldingsCarryBankScanTime(_, assert_eq)
    local out = StashData.Holdings({
        characters = {
            ["GOOD"] = { lastSeen = 90, bankScannedAt = 80, bagItems = {}, bankItems = { item(1, 1, nil, nil) } },
            ["OLD"] = { lastSeen = 90, bagItems = {}, bankItems = {} },
            ["JUNK"] = { lastSeen = 90, bankScannedAt = "x", bagItems = {}, bankItems = {} },
            ["ZERO"] = { lastSeen = 90, bankScannedAt = 0, bagItems = {}, bankItems = {} },
        },
    })
    assert_eq(out["GOOD"].bankScannedAt, 80, "a numeric bank scan time is carried")
    assert_eq(out["OLD"].bankScannedAt, nil, "saved data without the field gives nil")
    assert_eq(out["JUNK"].bankScannedAt, nil, "a text scan time gives nil")
    assert_eq(out["ZERO"].bankScannedAt, nil, "a zero scan time gives nil")
end

return tests
