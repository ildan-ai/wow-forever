local _ = ...

-- A saved talent read carries the level it was taken at; stale means
-- read at a lower level than the character now has (unspent points are
-- a normal state). The combined healing-and-damage Equip line must
-- explain both stats.

local F = loadfile("tests/mehlogear_fixture.lua")()

local S = {
    AGI = "ITEM_MOD_AGILITY_SHORT",
    STA = "ITEM_MOD_STAMINA_SHORT",
    ARMOR = "RESISTANCE0_NAME",
    SPH = "ITEM_MOD_SPELL_HEALING_DONE_SHORT",
    SPD = "ITEM_MOD_SPELL_DAMAGE_DONE_SHORT",
}

-- Sets verified directly on Weights.CLASSES and restores it, rethrowing
-- any error.  Copied from tests/mehlogear_consensus_test.lua.
local function withVerifiedDirect(Gear, class, fn)
    local entry = Gear.Weights.CLASSES[class]
    local saved = entry and entry.verified
    if entry then
        entry.verified = true
    end
    local ok, err = pcall(fn)
    if entry then
        entry.verified = saved
    end
    if not ok then
        error(err, 2)
    end
end

local tests = {}

-- 1. A level 27 Hunter with specLevel equal to the character level
--    (unspent points) uses the spec row and returns a verdict.
function tests.G4UnspentTalentPointsStillJudge(_, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear

    local wornSlots = { [6] = F.slot(9100, "[Worn]", "INVTYPE_WAIST") }
    local items = {
        ["[Worn]"] = { stats = { [S.ARMOR] = 48, [S.AGI] = 4, [S.STA] = 4 } },
        ["[Cand]"] = { stats = { [S.ARMOR] = 51, [S.AGI] = 5, [S.STA] = 5 } },
    }
    local record = F.record("HUNTER", 27, wornSlots,
        { spec = 1, specPoints = 17, specLevel = 27 })
    local api = F.api(items)
    local item = {
        itemID = 9002, link = "[Cand]", itemLevel = 20,
        equipLoc = "INVTYPE_WAIST", classID = 4, subclassID = 2,
    }

    withVerifiedDirect(Gear, "HUNTER", function()
        local v = Gear.Judge(api, record, item)
        assert_eq(type(v), "table",
            "G4: specLevel=27 matches level, verdict is a table")
        assert_eq(v.verdict, "upgrade",
            "G4: specLevel=27 sees an upgrade")
    end)
end

-- 2. A level 27 Hunter with specLevel=18 (read at a lower level, never
--    re-read) returns nil: the talent read is stale.
function tests.G4StaleTalentReadStaysSilent(_, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear

    local wornSlots = { [6] = F.slot(9100, "[Worn]", "INVTYPE_WAIST") }
    local items = {
        ["[Worn]"] = { stats = { [S.ARMOR] = 48, [S.AGI] = 4, [S.STA] = 4 } },
        ["[Cand]"] = { stats = { [S.ARMOR] = 51, [S.AGI] = 5, [S.STA] = 5 } },
    }
    local record = F.record("HUNTER", 27, wornSlots,
        { spec = 1, specPoints = 17, specLevel = 18 })
    local api = F.api(items)
    local item = {
        itemID = 9002, link = "[Cand]", itemLevel = 20,
        equipLoc = "INVTYPE_WAIST", classID = 4, subclassID = 2,
    }

    withVerifiedDirect(Gear, "HUNTER", function()
        local v = Gear.Judge(api, record, item)
        assert_eq(v, nil,
            "G4: specLevel=18 below level 27, stale, returns nil")
    end)
end

-- 3. A record without specLevel keeps the old points rule:
--    specPoints >= level - 9 is fresh, below that threshold is stale.
function tests.G4LegacyRecordWithoutSpecLevelKeepsPointsRule(_, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear

    local wornSlots = { [6] = F.slot(9100, "[Worn]", "INVTYPE_WAIST") }
    local items = {
        ["[Worn]"] = { stats = { [S.ARMOR] = 48, [S.AGI] = 4, [S.STA] = 4 } },
        ["[Cand]"] = { stats = { [S.ARMOR] = 51, [S.AGI] = 5, [S.STA] = 5 } },
    }
    local item = {
        itemID = 9002, link = "[Cand]", itemLevel = 20,
        equipLoc = "INVTYPE_WAIST", classID = 4, subclassID = 2,
    }

    -- level 27, specPoints 27 (>= 27 - 9 = 18), fresh, gets a verdict.
    local recordFresh = F.record("HUNTER", 27, wornSlots,
        { spec = 1, specPoints = 27 })
    local apiFresh = F.api(items)
    withVerifiedDirect(Gear, "HUNTER", function()
        local v = Gear.Judge(apiFresh, recordFresh, item)
        assert_eq(type(v), "table",
            "G4: legacy 27 points at level 27, verdict is a table")
    end)

    -- level 27, specPoints 17 (< 18), stale, returns nil.
    local recordStale = F.record("HUNTER", 27, wornSlots,
        { spec = 1, specPoints = 17 })
    local apiStale = F.api(items)
    withVerifiedDirect(Gear, "HUNTER", function()
        local v = Gear.Judge(apiStale, recordStale, item)
        assert_eq(v, nil,
            "G4: legacy 17 points at level 27, stale, returns nil")
    end)
end

-- 4. specLevel survives EnsureDB when valid; invalid values become nil.
function tests.G4SpecLevelSurvivesSaveAndLoad(_, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear
    local EnsureDB = Gear.EnsureDB

    -- A valid specLevel=27 survives.
    local db = {
        version = 1,
        characters = {
            ["g"] = {
                guid = "g", name = "A", class = "HUNTER", level = 27,
                slots = {}, spec = 1, specPoints = 17, specLevel = 27,
            },
        },
        settings = {},
    }
    EnsureDB(db)
    assert_eq(db.characters["g"].specLevel, 27,
        "G4: specLevel=27 survives EnsureDB")

    -- specLevel = "x" becomes nil.
    local db2 = {
        version = 1,
        characters = {
            ["g"] = {
                guid = "g", name = "A", class = "HUNTER", level = 27,
                slots = {}, spec = 1, specPoints = 17, specLevel = "x",
            },
        },
        settings = {},
    }
    EnsureDB(db2)
    assert_eq(db2.characters["g"].specLevel, nil,
        "G4: specLevel string becomes nil")

    -- specLevel = -1 becomes nil.
    local db3 = {
        version = 1,
        characters = {
            ["g"] = {
                guid = "g", name = "A", class = "HUNTER", level = 27,
                slots = {}, spec = 1, specPoints = 17, specLevel = -1,
            },
        },
        settings = {},
    }
    EnsureDB(db3)
    assert_eq(db3.characters["g"].specLevel, nil,
        "G4: specLevel -1 becomes nil")

    -- specLevel absent stays nil.
    local db4 = {
        version = 1,
        characters = {
            ["g"] = {
                guid = "g", name = "A", class = "HUNTER", level = 27,
                slots = {}, spec = 1, specPoints = 17,
            },
        },
        settings = {},
    }
    EnsureDB(db4)
    assert_eq(db4.characters["g"].specLevel, nil,
        "G4: absent specLevel stays nil")

    -- specLevel = 0/0 (NaN) becomes nil.
    local db5 = {
        version = 1,
        characters = {
            ["g"] = {
                guid = "g", name = "A", class = "HUNTER", level = 27,
                slots = {}, spec = 1, specPoints = 17, specLevel = 0/0,
            },
        },
        settings = {},
    }
    EnsureDB(db5)
    assert_eq(db5.characters["g"].specLevel, nil,
        "G4: specLevel NaN becomes nil")

    -- specLevel = math.huge becomes nil.
    local db6 = {
        version = 1,
        characters = {
            ["g"] = {
                guid = "g", name = "A", class = "HUNTER", level = 27,
                slots = {}, spec = 1, specPoints = 17, specLevel = math.huge,
            },
        },
        settings = {},
    }
    EnsureDB(db6)
    assert_eq(db6.characters["g"].specLevel, nil,
        "G4: specLevel infinity becomes nil")
end

-- 5. The combined Equip line "Increases healing done by up to 20 and
--    damage done by up to 7 for all magical spells and effects." is
--    understood: both the healing and damage numbers match the item
--    stats, so a cloth chest with those values is an upgrade for a
--    Mage and a Hunter.
function tests.G4RobeOfHealingGetsAMageVerdict(_, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear

    local items = {
        ["[Cand]"] = {
            stats = {
                [S.ARMOR] = 39,
                [S.SPH] = 20,
                [S.SPD] = 7,
            },
            lines = {
                { left = "Shimmering Robe of Healing" },
                { left = "Equip: Increases healing done by up to 20 and damage done by up to 7 for all magical spells and effects." },
            },
        },
    }
    local mageItem = {
        itemID = 9002, link = "[Cand]", itemLevel = 20,
        equipLoc = "INVTYPE_CHEST", classID = 4, subclassID = 1,
    }

    -- Mage level 20, spec 1 leveling, empty chest slot.
    local mageRecord = F.record("MAGE", 20, {},
        { spec = 1, specPoints = 10, specLevel = 20 })
    local mageApi = F.api(items)
    withVerifiedDirect(Gear, "MAGE", function()
        local v = Gear.Judge(mageApi, mageRecord, mageItem)
        assert_eq(type(v), "table",
            "G4: Mage combined line robe gets a table")
        assert_eq(v.verdict, "upgrade",
            "G4: Mage combined line robe is an upgrade")
    end)

    -- Hunter level 27, spec 1 leveling, empty chest slot (no worn items
    -- for the chest slot so the robe is an empty-slot gain).
    local hunterRecord = F.record("HUNTER", 27, {},
        { spec = 1, specPoints = 17, specLevel = 27 })
    local hunterItem = {
        itemID = 9002, link = "[Cand]", itemLevel = 20,
        equipLoc = "INVTYPE_CHEST", classID = 4, subclassID = 1,
    }
    local hunterApi = F.api(items)
    withVerifiedDirect(Gear, "HUNTER", function()
        local v = Gear.Judge(hunterApi, hunterRecord, hunterItem)
        assert_eq(type(v), "table",
            "G4: Hunter combined line robe gets a table (not nil)")
    end)
end

-- 6. The combined Equip line with numbers that disagree with the item
--    stats keeps the judge silent: false positives must not appear.
function tests.G4RobeLineWithDisagreeingNumbersStaysSilent(_, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear

    local baseStats = { [S.ARMOR] = 39, [S.SPH] = 20, [S.SPD] = 7 }
    local mageItem = {
        itemID = 9002, link = "[Cand]", itemLevel = 20,
        equipLoc = "INVTYPE_CHEST", classID = 4, subclassID = 1,
    }
    local mageRecord = F.record("MAGE", 20, {},
        { spec = 1, specPoints = 10, specLevel = 20 })

    -- Healing number in the line is 21, stat is 20: mismatch, nil.
    local itemsLine21 = {
        ["[Cand]"] = {
            stats = baseStats,
            lines = {
                { left = "Shimmering Robe of Healing" },
                { left = "Equip: Increases healing done by up to 21 and damage done by up to 7 for all magical spells and effects." },
            },
        },
    }
    withVerifiedDirect(Gear, "MAGE", function()
        local v = Gear.Judge(F.api(itemsLine21), mageRecord, mageItem)
        assert_eq(v, nil,
            "G4: healing 21 in line vs 20 in stats, nil")
    end)

    -- Damage number in the line is 8, stat is 7: mismatch, nil.
    local itemsLine22 = {
        ["[Cand]"] = {
            stats = baseStats,
            lines = {
                { left = "Shimmering Robe of Healing" },
                { left = "Equip: Increases healing done by up to 20 and damage done by up to 8 for all magical spells and effects." },
            },
        },
    }
    withVerifiedDirect(Gear, "MAGE", function()
        local v = Gear.Judge(F.api(itemsLine22), mageRecord, mageItem)
        assert_eq(v, nil,
            "G4: damage 8 in line vs 7 in stats, nil")
    end)

    -- Numbers swapped (7 and 20): mismatch for both, nil.
    local itemsLineSwapped = {
        ["[Cand]"] = {
            stats = baseStats,
            lines = {
                { left = "Shimmering Robe of Healing" },
                { left = "Equip: Increases healing done by up to 7 and damage done by up to 20 for all magical spells and effects." },
            },
        },
    }
    withVerifiedDirect(Gear, "MAGE", function()
        local v = Gear.Judge(F.api(itemsLineSwapped), mageRecord, mageItem)
        assert_eq(v, nil,
            "G4: swapped numbers in line vs stats, nil")
    end)
end

-- 7. The existing single-stat healing Equip line still works (positive
--    control; this already passes in G3).
function tests.G4SingleStatHealingLineStillWorks(_, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear

    local items = {
        ["[Cand]"] = {
            stats = { [S.SPH] = 20, [S.ARMOR] = 10 },
            lines = {
                { left = "Name" },
                { left = "Equip: Increases healing done by spells and effects by up to 20." },
            },
        },
    }
    local mageItem = {
        itemID = 9002, link = "[Cand]", itemLevel = 20,
        equipLoc = "INVTYPE_CHEST", classID = 4, subclassID = 1,
    }
    local mageRecord = F.record("MAGE", 20, {},
        { spec = 1, specPoints = 10, specLevel = 20 })

    withVerifiedDirect(Gear, "MAGE", function()
        local v = Gear.Judge(F.api(items), mageRecord, mageItem)
        assert_eq(type(v), "table",
            "G4: single-stat healing line still gives a verdict")
    end)
end

return tests