local _ = ...

-- Stat judge rules, part A: unverified classes, unloaded stats, item level never deciding, usability, spec rows and stale specs, margin edges, set pieces. Part B is tests/mehlogear_judge_rules_test.lua.

local F = loadfile("tests/mehlogear_fixture.lua")()

local near = function(a, b)
    return math.abs(a - b) < 1e-6
end

local tests = {}

-- Shorthand for stat keys.
local S = {
    STR = "ITEM_MOD_STRENGTH_SHORT",
    AGI = "ITEM_MOD_AGILITY_SHORT",
    STA = "ITEM_MOD_STAMINA_SHORT",
    INT = "ITEM_MOD_INTELLECT_SHORT",
    SPI = "ITEM_MOD_SPIRIT_SHORT",
    ARMOR = "RESISTANCE0_NAME",
    DPS = "ITEM_MOD_DAMAGE_PER_SECOND_SHORT",
}

-- Default leather chest candidate: cloth subclass for MAGE chest cloth.
local defaultCand = {
    itemID = 9002,
    link = "[Cand]",
    itemLevel = 20,
    equipLoc = "INVTYPE_CHEST",
    classID = 4,
    subclassID = 2,
}

-- Worn slot default.
local defaultWornSlots = { [5] = F.slot(9001, "[Worn]", "INVTYPE_CHEST") }

-- Worn and cand item specs for the ROGUE DRIVER items (AGI/STA/ARMOR).
local function driverItems(wornAgi, wornSta, wornArmor, candAgi, candSta, candArmor)
    return {
        ["[Worn]"] = { stats = { [S.AGI] = wornAgi, [S.STA] = wornSta, [S.ARMOR] = wornArmor } },
        ["[Cand]"] = { stats = { [S.AGI] = candAgi, [S.STA] = candSta, [S.ARMOR] = candArmor } },
    }
end

-- 1. JudgeUnverifiedClassIsSilent
function tests.JudgeUnverifiedClassIsSilent(_, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear
    local items = driverItems(7, 3, 40, 5, 5, 40)
    local record = F.record("ROGUE", 40, defaultWornSlots)
    local api = F.api(items)
    local item = {
        itemID = 9002,
        link = "[Cand]",
        itemLevel = 20,
        equipLoc = "INVTYPE_CHEST",
        classID = 4,
        subclassID = 2,
    }
    -- ROGUE is switched off for this test, so nil.
    F.withUnverified(Gear, "ROGUE", function()
        assert_eq(Gear.Judge(api, record, item), nil,
            "unverified ROGUE returns nil")
        -- Same items under withVerified for a DIFFERENT class (MAGE verified,
        -- record is ROGUE).
        F.withVerified(Gear, "MAGE", function()
            assert_eq(Gear.Judge(api, record, item), nil,
                "MAGE verified but ROGUE record returns nil")
        end)
    end)
end

-- 2. JudgeStatsNotLoadedIsUnknown
function tests.JudgeStatsNotLoadedIsUnknown(_, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear
    local function judge(...) return F.judge(Gear, ...) end

    -- ROGUE verified, cand spec stats = nil -> unknown.
    local itemsNoCandStats = {
        ["[Worn]"] = { stats = { [S.AGI] = 7, [S.STA] = 3, [S.ARMOR] = 40 } },
        ["[Cand]"] = { stats = nil },
    }
    local v = judge("ROGUE", 40, defaultWornSlots, itemsNoCandStats, defaultCand)
    assert_eq(type(v), "table", "nil cand stats gives a table")
    assert_eq(v.verdict, "unknown", "nil cand stats gives unknown")
    assert_eq(v.source, "stats", "nil cand stats source is stats")

    -- cand link absent from items -> unknown.
    local itemsMissingCand = {
        ["[Worn]"] = { stats = { [S.AGI] = 7, [S.STA] = 3, [S.ARMOR] = 40 } },
    }
    local cand = {
        itemID = 9002,
        link = "[Cand]",
        itemLevel = 20,
        equipLoc = "INVTYPE_CHEST",
        classID = 4,
        subclassID = 2,
    }
    local record = F.record("ROGUE", 40, defaultWornSlots)
    local api = F.api(itemsMissingCand)
    v = F.withVerified(Gear, "ROGUE", function()
        return Gear.Judge(api, record, cand)
    end)
    assert_eq(type(v), "table", "missing cand link gives a table")
    assert_eq(v.verdict, "unknown", "missing cand link gives unknown")
    assert_eq(v.source, "stats", "missing cand link source is stats")

    -- worn spec stats = nil -> unknown.
    local itemsWornNoStats = {
        ["[Worn]"] = { stats = nil },
        ["[Cand]"] = { stats = { [S.AGI] = 7, [S.STA] = 3, [S.ARMOR] = 40 } },
    }
    v = judge("ROGUE", 40, defaultWornSlots, itemsWornNoStats, defaultCand)
    assert_eq(type(v), "table", "nil worn stats gives a table")
    assert_eq(v.verdict, "unknown", "nil worn stats gives unknown")
    assert_eq(v.source, "stats", "nil worn stats source is stats")

    -- worn slot entry with no link -> unknown.
    local itemsNoWornLink = {
        ["[Cand]"] = { stats = { [S.AGI] = 7, [S.STA] = 3, [S.ARMOR] = 40 } },
    }
    local wornSlotsNolink = { [5] = { itemID = 9001, link = nil, itemLevel = 10, equipLoc = "INVTYPE_CHEST" } }
    v = judge("ROGUE", 40, wornSlotsNolink, itemsNoWornLink, defaultCand)
    assert_eq(type(v), "table", "worn slot no link gives a table")
    assert_eq(v.verdict, "unknown", "worn slot no link gives unknown")
    assert_eq(v.source, "stats", "worn slot no link source is stats")
end

-- 3. JudgeItemLevelNeverDecides
function tests.JudgeItemLevelNeverDecides(_, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear
    local function judge(...) return F.judge(Gear, ...) end

    -- ROGUE: cand itemLevel 99 with worse stats -> "not".
    local items = {
        ["[Worn]"] = { stats = { [S.AGI] = 8, [S.STA] = 2, [S.ARMOR] = 40 } },
        ["[Cand]"] = { stats = { [S.AGI] = 5, [S.STA] = 5, [S.ARMOR] = 40 } },
    }
    local cand = {
        itemID = 9002,
        link = "[Cand]",
        itemLevel = 99,
        equipLoc = "INVTYPE_CHEST",
        classID = 4,
        subclassID = 2,
    }
    local v = judge("ROGUE", 40, defaultWornSlots, items, cand)
    assert_eq(type(v), "table", "high iLvl worse stats gives a table")
    assert_eq(v.verdict, "not", "high iLvl worse stats is not")
    assert_eq(v.source, "stats", "high iLvl worse stats source is stats")

    -- cand itemLevel 1 with better stats -> "upgrade".
    items["[Worn]"] = { stats = { [S.AGI] = 5, [S.STA] = 5, [S.ARMOR] = 40 } }
    items["[Cand]"] = { stats = { [S.AGI] = 8, [S.STA] = 2, [S.ARMOR] = 40 } }
    cand.itemLevel = 1
    v = judge("ROGUE", 40, defaultWornSlots, items, cand)
    assert_eq(type(v), "table", "low iLvl better stats gives a table")
    assert_eq(v.verdict, "upgrade", "low iLvl better stats is upgrade")
    assert_eq(v.source, "stats", "low iLvl better stats source is stats")

    -- cand itemLevel nil with better stats -> "upgrade".
    items["[Worn]"] = { stats = { [S.AGI] = 5, [S.STA] = 5, [S.ARMOR] = 40 } }
    items["[Cand]"] = { stats = { [S.AGI] = 8, [S.STA] = 2, [S.ARMOR] = 40 } }
    cand.itemLevel = nil
    v = judge("ROGUE", 40, defaultWornSlots, items, cand)
    assert_eq(type(v), "table", "nil iLvl better stats gives a table")
    assert_eq(v.verdict, "upgrade", "nil iLvl better stats is upgrade")
    assert_eq(v.source, "stats", "nil iLvl better stats source is stats")
end

-- 4. JudgeUnusableArmorIsNot
function tests.JudgeUnusableArmorIsNot(_, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear
    local function judge(...) return F.judge(Gear, ...) end

    -- MAGE cand plate (4, 4) chest with strong stats -> "not".
    local items = {
        ["[Worn]"] = { stats = { [S.INT] = 8, [S.ARMOR] = 20 } },
        ["[Cand]"] = { stats = { [S.INT] = 50, [S.ARMOR] = 300 } },
    }
    local cand = {
        itemID = 9002,
        link = "[Cand]",
        itemLevel = 20,
        equipLoc = "INVTYPE_CHEST",
        classID = 4,
        subclassID = 4,
    }
    local v = judge("MAGE", 40, defaultWornSlots, items, cand, { noLines = true })
    assert_eq(type(v), "table", "MAGE plate cand gives a table")
    assert_eq(v.verdict, "not", "MAGE plate cand is not")
    assert_eq(v.source, "stats", "MAGE plate cand source is stats")

    -- HUNTER level 39 mail (4, 3) -> "not" (mail at 40).
    cand.subclassID = 3
    v = judge("HUNTER", 39, defaultWornSlots, items, cand, { noLines = true })
    assert_eq(v.verdict, "not", "HUNTER 39 mail is not")

    -- HUNTER level 40 mail -> "upgrade".
    v = judge("HUNTER", 40, defaultWornSlots, items, cand)
    assert_eq(v.verdict, "upgrade", "HUNTER 40 mail is upgrade")
    assert_eq(v.source, "stats", "HUNTER 40 mail source is stats")

    -- WARRIOR level 40 plate -> "upgrade".
    cand.subclassID = 4
    v = judge("WARRIOR", 40, defaultWornSlots, items, cand)
    assert_eq(v.verdict, "upgrade", "WARRIOR 40 plate is upgrade")
    assert_eq(v.source, "stats", "WARRIOR 40 plate source is stats")

    -- A weapon: MAGE cand INVTYPE_WEAPONMAINHAND (2, 0) axe -> "not".
    local weaponItems = {
        ["[Worn]"] = { stats = { [S.STR] = 5 } },
        ["[Cand]"] = { stats = { [S.STR] = 5 }, speed = 2.0 },
    }
    local weaponCand = {
        itemID = 9002,
        link = "[Cand]",
        itemLevel = 20,
        equipLoc = "INVTYPE_WEAPONMAINHAND",
        classID = 2,
        subclassID = 0,
    }
    local weaponSlots = { [16] = F.slot(9001, "[Worn]", "INVTYPE_WEAPONMAINHAND") }
    v = judge("MAGE", 40, weaponSlots, weaponItems, weaponCand, { noLines = true })
    assert_eq(type(v), "table", "MAGE axe cand gives a table")
    assert_eq(v.verdict, "not", "MAGE axe cand is not")
    assert_eq(v.source, "stats", "MAGE axe cand source is stats")

    -- Unknown usability: cand classID nil and subclassID nil with noLines -> nil.
    local unknownCand = {
        itemID = 9002,
        link = "[Cand]",
        itemLevel = 20,
        equipLoc = "INVTYPE_CHEST",
        classID = nil,
        subclassID = nil,
    }
    v = judge("MAGE", 40, defaultWornSlots, items, unknownCand, { noLines = true })
    assert_eq(v, nil, "unknown usability gives nil")
end

-- 5. JudgeTooltipRedLineMeansNot
function tests.JudgeTooltipRedLineMeansNot(_, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear
    local function judge(...) return F.judge(Gear, ...) end

    -- record.guid equals the api guid (default), lines available.
    -- Cand spec with red = { "Plate" } -> "not".
    local items = {
        ["[Worn]"] = { stats = { [S.INT] = 8, [S.ARMOR] = 20 } },
        ["[Cand]"] = { stats = { [S.INT] = 10, [S.ARMOR] = 20 }, red = { "Plate" } },
    }
    local cand = {
        itemID = 9002,
        link = "[Cand]",
        itemLevel = 20,
        equipLoc = "INVTYPE_CHEST",
        classID = 4,
        subclassID = 4,
    }
    local v = judge("MAGE", 40, defaultWornSlots, items, cand)
    assert_eq(type(v), "table", "red line cand gives a table")
    assert_eq(v.verdict, "not", "red line cand is not")
    assert_eq(v.source, "stats", "red line cand source is stats")

    -- Same cand without red lines and with usable tables -> "upgrade".
    items["[Cand]"] = { stats = { [S.INT] = 10, [S.ARMOR] = 20 } }
    cand.subclassID = 1
    v = judge("MAGE", 40, defaultWornSlots, items, cand)
    assert_eq(v.verdict, "upgrade", "no red line usable cand is upgrade")
    assert_eq(v.source, "stats", "no red line usable cand source is stats")

    -- MAGE cand plate chest with NO red line (tooltip says wearable but
    -- tables say no) -> nil (conflict, silence).
    items["[Cand]"] = { stats = { [S.INT] = 10, [S.ARMOR] = 300 } }
    cand.subclassID = 4
    v = judge("MAGE", 40, defaultWornSlots, items, cand)
    assert_eq(v, nil, "MAGE plate without red line gives nil (conflict)")
end

-- 6. JudgeOtherCharacterNeedsACleanTooltip
function tests.JudgeOtherCharacterNeedsACleanTooltip(_, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear
    local function judge(...) return F.judge(Gear, ...) end

    -- ROGUE record with guid "guid-other", api guid "guid-me".
    -- Leather chest with better stats, lines available.
    local items = {
        ["[Worn]"] = { stats = { [S.AGI] = 5, [S.STA] = 5, [S.ARMOR] = 40 } },
        ["[Cand]"] = {
            stats = { [S.AGI] = 8, [S.STA] = 3, [S.ARMOR] = 40 },
            red = { "Leather" },
        },
    }
    local cand = {
        itemID = 9002,
        link = "[Cand]",
        itemLevel = 20,
        equipLoc = "INVTYPE_CHEST",
        classID = 4,
        subclassID = 2,
    }
    -- With lines: red "Leather" is ignored for other character -> "upgrade".
    local v = judge("ROGUE", 40, defaultWornSlots, items, cand, nil, { guid = "guid-other" })
    assert_eq(type(v), "table", "other char with lines gives a table")
    assert_eq(v.verdict, "upgrade", "other char with lines is upgrade")
    assert_eq(v.source, "stats", "other char with lines source is stats")

    -- With apiOpts noLines = true -> nil.
    v = judge("ROGUE", 40, defaultWornSlots, items, cand, { noLines = true }, { guid = "guid-other" })
    assert_eq(v, nil, "other char noLines gives nil")

    -- Extra = { "Requires Blacksmithing (150)" } -> nil.
    items["[Cand]"] = {
        stats = { [S.AGI] = 8, [S.STA] = 3, [S.ARMOR] = 40 },
        red = { "Leather" },
        extra = { "Requires Blacksmithing (150)" },
    }
    v = judge("ROGUE", 40, defaultWornSlots, items, cand, nil, { guid = "guid-other" })
    assert_eq(v, nil, "other char with blacksmithing gives nil")

    -- Extra = { "Races: Orc" } -> nil.
    items["[Cand]"] = {
        stats = { [S.AGI] = 8, [S.STA] = 3, [S.ARMOR] = 40 },
        red = { "Leather" },
        extra = { "Races: Orc" },
    }
    v = judge("ROGUE", 40, defaultWornSlots, items, cand, nil, { guid = "guid-other" })
    assert_eq(v, nil, "other char with races line gives nil")

    -- Extra = { "Classes: Warrior" } -> "not".
    items["[Cand]"] = {
        stats = { [S.AGI] = 8, [S.STA] = 3, [S.ARMOR] = 40 },
        red = { "Leather" },
        extra = { "Classes: Warrior" },
    }
    v = judge("ROGUE", 40, defaultWornSlots, items, cand, nil, { guid = "guid-other" })
    assert_eq(type(v), "table", "other char with Warrior class line gives a table")
    assert_eq(v.verdict, "not", "other char with Warrior class line is not")
    assert_eq(v.source, "stats", "other char with Warrior class line source is stats")

    -- Extra = { "Classes: Rogue" } -> "upgrade".
    items["[Cand]"] = {
        stats = { [S.AGI] = 8, [S.STA] = 3, [S.ARMOR] = 40 },
        red = { "Leather" },
        extra = { "Classes: Rogue" },
    }
    v = judge("ROGUE", 40, defaultWornSlots, items, cand, nil, { guid = "guid-other" })
    assert_eq(v.verdict, "upgrade", "other char with Rogue class line is upgrade")
    assert_eq(v.source, "stats", "other char with Rogue class line source is stats")

    -- Extra = { "Requires Level 30" } -> "upgrade".
    items["[Cand]"] = {
        stats = { [S.AGI] = 8, [S.STA] = 3, [S.ARMOR] = 40 },
        red = { "Leather" },
        extra = { "Requires Level 30" },
    }
    v = judge("ROGUE", 40, defaultWornSlots, items, cand, nil, { guid = "guid-other" })
    assert_eq(v.verdict, "upgrade", "other char with level req line is upgrade")
    assert_eq(v.source, "stats", "other char with level req line source is stats")
end

-- 7. JudgeSpecRowsAndStaleSpec
function tests.JudgeSpecRowsAndStaleSpec(_, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear
    local function judge(...) return F.judge(Gear, ...) end

    -- WARRIOR level 40, plate chest (4, 4).
    -- Dps chest (worn: { STR 9, STA 3, ARMOR 150 }), tank chest (cand: { STA 8, STR 3, ARMOR 150 }).
    -- Tank row: worn: 9*0.8 + 3*2 + 150*0.1 = 7.2 + 6 + 15 = 28.2
    --          cand: 3*0.8 + 8*2 + 150*0.1 = 2.4 + 16 + 15 = 33.4
    -- Spec 3 (tank) with specPoints 40 -> "upgrade" for swapped pair (cand is tank chest).
    local items = {
        ["[Worn]"] = { stats = { [S.STR] = 9, [S.STA] = 3, [S.ARMOR] = 150 } },
        ["[Cand]"] = { stats = { [S.STA] = 8, [S.STR] = 3, [S.ARMOR] = 150 } },
    }
    local cand = {
        itemID = 9002,
        link = "[Cand]",
        itemLevel = 20,
        equipLoc = "INVTYPE_CHEST",
        classID = 4,
        subclassID = 4,
    }

    -- spec 3 with specPoints 40 -> "upgrade" (tank row: worn 28.2, cand 33.4).
    local v = judge("WARRIOR", 40, defaultWornSlots, items, cand, nil, { spec = 3, specPoints = 40 })
    assert_eq(type(v), "table", "spec 3 swap gives a table")
    assert_eq(v.verdict, "upgrade", "spec 3 tank row for tank chest is upgrade")
    assert_eq(v.source, "stats", "spec 3 source is stats")

    -- spec 1 with specPoints 40 -> "not" (dps row).
    v = judge("WARRIOR", 40, defaultWornSlots, items, cand, nil, { spec = 1, specPoints = 40 })
    assert_eq(v.verdict, "not", "spec 1 dps row for tank chest is not")
    assert_eq(v.source, "stats", "spec 1 source is stats")

    -- spec 2 with specPoints 40 -> "not".
    v = judge("WARRIOR", 40, defaultWornSlots, items, cand, nil, { spec = 2, specPoints = 40 })
    assert_eq(v.verdict, "not", "spec 2 for tank chest is not")
    assert_eq(v.source, "stats", "spec 2 source is stats")

    -- spec nil with specPoints 40 -> "not" (default is STR_MELEE).
    v = judge("WARRIOR", 40, defaultWornSlots, items, cand, nil, { spec = nil, specPoints = 40 })
    assert_eq(v.verdict, "not", "spec nil default row for tank chest is not")
    assert_eq(v.source, "stats", "spec nil source is stats")

    -- spec 3 with specPoints 30 (below level - 9 = 31, stale) -> "not".
    v = judge("WARRIOR", 40, defaultWornSlots, items, cand, nil, { spec = 3, specPoints = 30 })
    assert_eq(v.verdict, "not", "spec 3 stale (30 points) is not")
    assert_eq(v.source, "stats", "spec 3 stale source is stats")

    -- spec 3 with specPoints 31 -> "upgrade".
    v = judge("WARRIOR", 40, defaultWornSlots, items, cand, nil, { spec = 3, specPoints = 31 })
    assert_eq(v.verdict, "upgrade", "spec 3 fresh (31 points) is upgrade")
    assert_eq(v.source, "stats", "spec 3 fresh source is stats")

    -- spec 3 with specPoints nil -> "not".
    v = judge("WARRIOR", 40, defaultWornSlots, items, cand, nil, { spec = 3, specPoints = nil })
    assert_eq(v.verdict, "not", "spec 3 nil specPoints is not")
    assert_eq(v.source, "stats", "spec 3 nil specPoints source is stats")

    -- spec 4 (out of range) -> "not".
    v = judge("WARRIOR", 40, defaultWornSlots, items, cand, nil, { spec = 4, specPoints = 40 })
    assert_eq(v.verdict, "not", "spec 4 out of range is not")
    assert_eq(v.source, "stats", "spec 4 source is stats")

    -- spec "3" (string) -> "not".
    v = judge("WARRIOR", 40, defaultWornSlots, items, cand, nil, { spec = "3", specPoints = 40 })
    assert_eq(v.verdict, "not", "spec \"3\" string is not")
    assert_eq(v.source, "stats", "spec \"3\" source is stats")
end

-- 8. JudgeMarginEdges
function tests.JudgeMarginEdges(_, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear
    local function judge(...) return F.judge(Gear, ...) end

    -- MAGE chest cloth, worn { INT 1000 }.
    local items = {
        ["[Worn]"] = { stats = { [S.INT] = 1000 } },
        ["[Cand]"] = { stats = {} },
    }
    local cand = {
        itemID = 9002,
        link = "[Cand]",
        itemLevel = 20,
        equipLoc = "INVTYPE_CHEST",
        classID = 4,
        subclassID = 1,
    }

    -- cand INT 1049 -> nil (below +5%).
    items["[Cand]"] = { stats = { [S.INT] = 1049 } }
    local v = judge("MAGE", 40, defaultWornSlots, items, cand)
    assert_eq(v, nil, "INT 1049 vs 1000 gives nil (below armor margin)")

    -- cand INT 1050 -> "upgrade" with percent near 0.05.
    items["[Cand]"] = { stats = { [S.INT] = 1050 } }
    v = judge("MAGE", 40, defaultWornSlots, items, cand)
    assert_eq(type(v), "table", "INT 1050 vs 1000 gives a table")
    assert_eq(v.verdict, "upgrade", "INT 1050 vs 1000 is upgrade")
    assert_eq(v.source, "stats", "INT 1050 source is stats")
    assert_eq(near(v.percent, 0.05), true,
        "INT 1050 percent near 0.05, got " .. tostring(v.percent))

    -- cand INT 951 -> nil (below 5%).
    items["[Worn]"] = { stats = { [S.INT] = 1000 } }
    items["[Cand]"] = { stats = { [S.INT] = 951 } }
    v = judge("MAGE", 40, defaultWornSlots, items, cand)
    assert_eq(v, nil, "INT 951 vs 1000 gives nil (above -5%)")

    -- cand INT 950 -> "not".
    items["[Cand]"] = { stats = { [S.INT] = 950 } }
    v = judge("MAGE", 40, defaultWornSlots, items, cand)
    assert_eq(type(v), "table", "INT 950 vs 1000 gives a table")
    assert_eq(v.verdict, "not", "INT 950 vs 1000 is not")
    assert_eq(v.source, "stats", "INT 950 source is stats")

    -- Weapons: WARRIOR level 40 INVTYPE_WEAPONMAINHAND (2, 7).
    local weaponItems = {
        ["[Worn]"] = { stats = { [S.STR] = 500 }, speed = 2.0 },
        ["[Cand]"] = { stats = {}, speed = 2.0 },
    }
    local weaponCand = {
        itemID = 9002,
        link = "[Cand]",
        itemLevel = 20,
        equipLoc = "INVTYPE_WEAPONMAINHAND",
        classID = 2,
        subclassID = 7,
    }
    local weaponSlots = { [16] = F.slot(9001, "[Worn]", "INVTYPE_WEAPONMAINHAND") }

    -- cand STR 549 -> nil (below 10% weapon margin).
    weaponItems["[Cand]"] = { stats = { [S.STR] = 549 }, speed = 2.0 }
    v = judge("WARRIOR", 40, weaponSlots, weaponItems, weaponCand, nil, { spec = nil, specPoints = 40 })
    assert_eq(v, nil, "STR 549 vs 500 gives nil (below weapon margin)")

    -- cand STR 550 -> "upgrade".
    weaponItems["[Cand]"] = { stats = { [S.STR] = 550 }, speed = 2.0 }
    v = judge("WARRIOR", 40, weaponSlots, weaponItems, weaponCand, nil, { spec = nil, specPoints = 40 })
    assert_eq(type(v), "table", "STR 550 vs 500 gives a table")
    assert_eq(v.verdict, "upgrade", "STR 550 vs 500 is upgrade")
    assert_eq(v.source, "stats", "STR 550 source is stats")

    -- cand STR 451 -> nil (above -10%).
    weaponItems["[Worn]"] = { stats = { [S.STR] = 500 }, speed = 2.0 }
    weaponItems["[Cand]"] = { stats = { [S.STR] = 451 }, speed = 2.0 }
    v = judge("WARRIOR", 40, weaponSlots, weaponItems, weaponCand, nil, { spec = nil, specPoints = 40 })
    assert_eq(v, nil, "STR 451 vs 500 gives nil (above -10%)")

    -- cand STR 450 -> "not".
    weaponItems["[Cand]"] = { stats = { [S.STR] = 450 }, speed = 2.0 }
    v = judge("WARRIOR", 40, weaponSlots, weaponItems, weaponCand, nil, { spec = nil, specPoints = 40 })
    assert_eq(type(v), "table", "STR 450 vs 500 gives a table")
    assert_eq(v.verdict, "not", "STR 450 vs 500 is not")
    assert_eq(v.source, "stats", "STR 450 source is stats")
end

-- 9. JudgeSetPiecesAreLow
-- Set pieces now produce a low confidence verdict instead of nil.
function tests.JudgeSetPiecesAreLow(_, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear
    local function judge(...) return F.judge(Gear, ...) end

    local items = {
        ["[Worn]"] = { stats = { [S.AGI] = 5, [S.STA] = 5, [S.ARMOR] = 40 } },
        ["[Cand]"] = { stats = { [S.AGI] = 8, [S.STA] = 3, [S.ARMOR] = 40 } },
    }

    -- cand spec set = 12 -> low.
    items["[Cand]"] = { stats = { [S.AGI] = 8, [S.STA] = 3, [S.ARMOR] = 40 }, set = 12 }
    local v = judge("ROGUE", 40, defaultWornSlots, items, defaultCand)
    assert_eq(type(v), "table", "cand set 12 returns a table")
    assert_eq(v.verdict, "upgrade", "cand set 12 is upgrade")
    assert_eq(v.confidence, "low", "cand set 12 low confidence")
    local foundCandSet, _ = string.find(tostring(v.reason), "Ignores the set bonus")
    assert_eq(foundCandSet ~= nil, true,
        "cand set 12 reason contains Ignores the set bonus, got " .. tostring(v.reason))

    -- worn spec set = 12 -> low.
    items["[Cand]"] = { stats = { [S.AGI] = 8, [S.STA] = 3, [S.ARMOR] = 40 } }
    items["[Worn]"] = { stats = { [S.AGI] = 5, [S.STA] = 5, [S.ARMOR] = 40 }, set = 12 }
    v = judge("ROGUE", 40, defaultWornSlots, items, defaultCand)
    assert_eq(type(v), "table", "worn set 12 returns a table")
    assert_eq(v.verdict, "upgrade", "worn set 12 is upgrade")
    assert_eq(v.confidence, "low", "worn set 12 low confidence")
    local foundWornSet, _ = string.find(tostring(v.reason), "Ignores the set bonus")
    assert_eq(foundWornSet ~= nil, true,
        "worn set 12 reason contains Ignores the set bonus, got " .. tostring(v.reason))

    -- apiOpts noInfo = true -> nil (GetItemInfo returns nil, no set known).
    items["[Worn]"] = { stats = { [S.AGI] = 5, [S.STA] = 5, [S.ARMOR] = 40 } }
    items["[Cand]"] = { stats = { [S.AGI] = 8, [S.STA] = 3, [S.ARMOR] = 40 } }
    v = judge("ROGUE", 40, defaultWornSlots, items, defaultCand, { noInfo = true })
    assert_eq(v, nil, "noInfo gives nil")

    -- cand spec noInfo = true -> nil.
    items["[Cand]"] = { stats = { [S.AGI] = 8, [S.STA] = 3, [S.ARMOR] = 40 }, noInfo = true }
    items["[Worn]"] = { stats = { [S.AGI] = 5, [S.STA] = 5, [S.ARMOR] = 40 } }
    v = judge("ROGUE", 40, defaultWornSlots, items, defaultCand)
    assert_eq(v, nil, "cand noInfo gives nil")

    -- Same items with set = nil -> "upgrade".
    items["[Cand]"] = { stats = { [S.AGI] = 8, [S.STA] = 3, [S.ARMOR] = 40 } }
    items["[Worn]"] = { stats = { [S.AGI] = 5, [S.STA] = 5, [S.ARMOR] = 40 } }
    v = judge("ROGUE", 40, defaultWornSlots, items, defaultCand)
    assert_eq(type(v), "table", "no set gives a table")
    assert_eq(v.verdict, "upgrade", "no set is upgrade")
    assert_eq(v.source, "stats", "no set source is stats")
end

return tests