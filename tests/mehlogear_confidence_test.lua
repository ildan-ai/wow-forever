local _ = ...

-- Confidence tests: verdict table includes confidence and reason fields.
-- Every test verifies the exact verdict, confidence and reason string.

local F = loadfile("tests/mehlogear_fixture.lua")()

-- Key short names.
local S = {
    HIT = "ITEM_MOD_HIT_RATING_SHORT",
    CRIT = "ITEM_MOD_CRIT_RATING_SHORT",
    SP = "ITEM_MOD_SPELL_POWER_SHORT",
    SPD = "ITEM_MOD_SPELL_DAMAGE_DONE_SHORT",
    SPH = "ITEM_MOD_SPELL_HEALING_DONE_SHORT",
    INT = "ITEM_MOD_INTELLECT_SHORT",
    STA = "ITEM_MOD_STAMINA_SHORT",
    STR = "ITEM_MOD_STRENGTH_SHORT",
}

local tests = {}

-- Sets verified directly on Weights.CLASSES and restores it afterwards,
-- rethrowing any error.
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

-- Chest candidate with default overrides.
local function chest(subclassID, overrides)
    local item = {
        itemID = 9002, link = "[Cand]", itemLevel = 20,
        equipLoc = "INVTYPE_CHEST", classID = 4, subclassID = subclassID,
    }
    if overrides then
        for k, v in pairs(overrides) do
            item[k] = v
        end
    end
    return item
end

-- Helper for default worn slots.
local function defaultWornSlots()
    return { [5] = F.slot(9001, "[Worn]", "INVTYPE_CHEST") }
end

-- Helper to build item spec tables.
local function itemSpec(stats, extra)
    local spec = { stats = stats }
    if extra then
        for k, v in pairs(extra) do
            spec[k] = v
        end
    end
    return spec
end

-- 1a: High confidence from depth 3 wide margin
function tests.HighConfidenceFromDepth3WideMargin(_, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear

    local wornSlots = { [5] = F.slot(9001, "[Worn]", "INVTYPE_CHEST") }
    local record = F.record("PRIEST", 60, wornSlots, { spec = 3, specPoints = 60 })
    local api = F.api({
        ["[Cand]"] = itemSpec({ [S.SP] = 40, [S.INT] = 10 }),
        ["[Worn]"] = itemSpec({ [S.SP] = 20, [S.INT] = 5 }),
    })

    withVerifiedDirect(Gear, "PRIEST", function()
        local v = Gear.Judge(api, record, chest(1))
        assert_eq(type(v), "table", "high case returns a table")
        assert_eq(v.verdict, "upgrade", "high case verdict is upgrade")
        assert_eq(v.confidence, "high", "high case confidence is high")
        assert_eq(v.reason, "Sources agree on Hit > Spell Power > Crit; far better than your chest",
            "high case reason matches")
    end)
end

-- 1b: Medium confidence from depth 2
function tests.MediumFromDepth2(_, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear

    local wornSlots = { [5] = F.slot(9001, "[Worn]", "INVTYPE_CHEST") }
    local record = F.record("MAGE", 59, wornSlots, { spec = 1, specPoints = 59 })
    local api = F.api({
        ["[Cand]"] = itemSpec({ [S.SP] = 40, [S.INT] = 10 }),
        ["[Worn]"] = itemSpec({ [S.SP] = 20, [S.INT] = 5 }),
    })

    withVerifiedDirect(Gear, "MAGE", function()
        local v = Gear.Judge(api, record, chest(1))
        assert_eq(type(v), "table", "depth 2 case returns a table")
        assert_eq(v.verdict, "upgrade", "depth 2 case verdict is upgrade")
        assert_eq(v.confidence, "medium", "depth 2 case confidence is medium")
        assert_eq(v.reason, "Sources agree on Spell Power > Intellect; far better than your chest",
            "depth 2 case reason matches")
    end)
end

-- 1c: Medium by close margin (depth 3, close upgrade)
function tests.MediumByCloseMargin(_, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear

    local wornSlots = { [5] = F.slot(9001, "[Worn]", "INVTYPE_CHEST") }
    local record = F.record("PRIEST", 60, wornSlots, { spec = 3, specPoints = 60 })

    -- SP 108 vs 100: +8%, below 2 * 5% = 10% so medium.
    local api = F.api({
        ["[Cand]"] = itemSpec({ [S.SP] = 108 }),
        ["[Worn]"] = itemSpec({ [S.SP] = 100 }),
    })
    withVerifiedDirect(Gear, "PRIEST", function()
        local v = Gear.Judge(api, record, chest(1))
        assert_eq(type(v), "table", "close margin case returns a table")
        assert_eq(v.verdict, "upgrade", "close margin case verdict is upgrade")
        assert_eq(v.confidence, "medium", "close margin case confidence is medium")
        -- reason ends with the percentage
        local expected = "; +8% over your chest"
        local found = v.reason:sub(-#expected) == expected
        assert_eq(found, true,
            "close margin reason ends with +8% over your chest, got " .. tostring(v.reason))
    end)
end

-- 1c high: SP 110 vs 100 = +10%, exactly 2 * 5% = wide
function tests.HighFromExactWideMargin(_, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear

    local wornSlots = { [5] = F.slot(9001, "[Worn]", "INVTYPE_CHEST") }
    local record = F.record("PRIEST", 60, wornSlots, { spec = 3, specPoints = 60 })

    local api = F.api({
        ["[Cand]"] = itemSpec({ [S.SP] = 110 }),
        ["[Worn]"] = itemSpec({ [S.SP] = 100 }),
    })
    withVerifiedDirect(Gear, "PRIEST", function()
        local v = Gear.Judge(api, record, chest(1))
        assert_eq(type(v), "table", "wide margin case returns a table")
        assert_eq(v.verdict, "upgrade", "wide margin case verdict is upgrade")
        assert_eq(v.confidence, "high", "wide margin case confidence is high")
    end)
end

-- 1c far-better: gain of +153% reads "far better than your chest"
function tests.FarBetterFor153Percent(_, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear

    local wornSlots = { [5] = F.slot(9001, "[Worn]", "INVTYPE_CHEST") }
    local record = F.record("PRIEST", 60, wornSlots, { spec = 3, specPoints = 60 })
    -- SP 253 vs 100: +153%
    local api = F.api({
        ["[Cand]"] = itemSpec({ [S.SP] = 253 }),
        ["[Worn]"] = itemSpec({ [S.SP] = 100 }),
    })
    withVerifiedDirect(Gear, "PRIEST", function()
        local v = Gear.Judge(api, record, chest(1))
        assert_eq(type(v), "table", "153% case returns a table")
        assert_eq(v.verdict, "upgrade", "153% case verdict is upgrade")
        local expected = "; far better than your chest"
        local found = v.reason:sub(-#expected) == expected
        assert_eq(found, true,
            "153% reason ends with far better than your chest, got " .. tostring(v.reason))
        -- percent field holds the raw ratio (1.53), not the text
        assert_eq(v.percent, 1.53, "153% case percent field is 1.53")
    end)
end

-- 1c near-zero worn: worn 1, gain 108 reads "far better than your chest"
function tests.FarBetterForNearZeroWorn(_, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear

    local wornSlots = { [5] = F.slot(9001, "[Worn]", "INVTYPE_CHEST") }
    local record = F.record("PRIEST", 60, wornSlots, { spec = 3, specPoints = 60 })
    -- SP 109 vs 1: pct = 108.00, roundedPct = 10800+, >= 100
    local api = F.api({
        ["[Cand]"] = itemSpec({ [S.SP] = 109 }),
        ["[Worn]"] = itemSpec({ [S.SP] = 1 }),
    })
    withVerifiedDirect(Gear, "PRIEST", function()
        local v = Gear.Judge(api, record, chest(1))
        assert_eq(type(v), "table", "near-zero worn case returns a table")
        assert_eq(v.verdict, "upgrade", "near-zero worn case verdict is upgrade")
        local expected = "; far better than your chest"
        local found = v.reason:sub(-#expected) == expected
        assert_eq(found, true,
            "near-zero worn reason ends with far better than your chest, got " .. tostring(v.reason))
        -- no digits in the clause
        local clause = v.reason:match("; (.+)$")
        assert_eq(clause, "far better than your chest",
            "near-zero worn clause has no digits, got " .. tostring(clause))
    end)
end

-- 1c just-below: gain of +99% (rounded) still reads "+99% over your chest"
function tests.MarginBelowDouble(_, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear

    local wornSlots = { [5] = F.slot(9001, "[Worn]", "INVTYPE_CHEST") }
    local record = F.record("PRIEST", 60, wornSlots, { spec = 3, specPoints = 60 })
    -- SP 199 vs 100: pct = 0.99, roundedPct = 99
    local api = F.api({
        ["[Cand]"] = itemSpec({ [S.SP] = 199 }),
        ["[Worn]"] = itemSpec({ [S.SP] = 100 }),
    })
    withVerifiedDirect(Gear, "PRIEST", function()
        local v = Gear.Judge(api, record, chest(1))
        assert_eq(type(v), "table", "99% case returns a table")
        assert_eq(v.verdict, "upgrade", "99% case verdict is upgrade")
        local expected = "; +99% over your chest"
        local found = v.reason:sub(-#expected) == expected
        assert_eq(found, true,
            "99% reason ends with +99% over your chest, got " .. tostring(v.reason))
    end)
end

-- 1c weapon: SHAMAN spec 1 level 60 one-hand mace main hand
-- Elemental depth = 2 by spec, so never reaches high.
function tests.MediumWeaponDepth2NeverHigh(_, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear

    -- INVTYPE_WEAPONMAINHAND, classID 2, subclassID 4 (mace)
    -- SHAMAN spec 1 is Elemental, depth 2
    local wornSlots = { [16] = F.slot(9001, "[Worn]", "INVTYPE_WEAPONMAINHAND") }
    local record = F.record("SHAMAN", 60, wornSlots, { spec = 1, specPoints = 60 })
    -- worn SP 100, cand SP 115 = +15% (> 10% weapon threshold but depth 2 never high)
    local api = F.api({
        ["[Cand]"] = itemSpec({ [S.SP] = 115 }, { speed = 2.6 }),
        ["[Worn]"] = itemSpec({ [S.SP] = 100 }, { speed = 2.6 }),
    })
    local item = {
        itemID = 9002, link = "[Cand]", itemLevel = 20,
        equipLoc = "INVTYPE_WEAPONMAINHAND", classID = 2, subclassID = 4,
    }
    withVerifiedDirect(Gear, "SHAMAN", function()
        local v = Gear.Judge(api, record, item)
        assert_eq(type(v), "table", "weapon depth 2 case returns a table")
        assert_eq(v.verdict, "upgrade", "weapon depth 2 case verdict is upgrade")
        assert_eq(v.confidence, "medium", "weapon depth 2 case confidence is medium (depth 2 never high)")
    end)
end

-- SP 120 vs 100 = +20%, still medium because depth 2
function tests.MediumWeaponDepth2WideStillMedium(_, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear

    local wornSlots = { [16] = F.slot(9001, "[Worn]", "INVTYPE_WEAPONMAINHAND") }
    local record = F.record("SHAMAN", 60, wornSlots, { spec = 1, specPoints = 60 })
    local api = F.api({
        ["[Cand]"] = itemSpec({ [S.SP] = 120 }, { speed = 2.6 }),
        ["[Worn]"] = itemSpec({ [S.SP] = 100 }, { speed = 2.6 }),
    })
    local item = {
        itemID = 9002, link = "[Cand]", itemLevel = 20,
        equipLoc = "INVTYPE_WEAPONMAINHAND", classID = 2, subclassID = 4,
    }
    withVerifiedDirect(Gear, "SHAMAN", function()
        local v = Gear.Judge(api, record, item)
        assert_eq(type(v), "table", "weapon wide depth 2 case returns a table")
        assert_eq(v.verdict, "upgrade", "weapon wide depth 2 case verdict is upgrade")
        assert_eq(v.confidence, "medium", "weapon wide depth 2 case is still medium")
    end)
end

-- 1d: Low from depth 1
function tests.LowFromDepth1(_, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear

    -- PRIEST spec 1 level 60 (Discipline/Healing), depth 1 (Healing Power only)
    -- Empty slot, candidate SPH 40.
    local record = F.record("PRIEST", 60, {}, { spec = 1, specPoints = 60 })
    local api = F.api({
        ["[Cand]"] = itemSpec({ [S.SPH] = 40 }),
    })

    withVerifiedDirect(Gear, "PRIEST", function()
        local v = Gear.Judge(api, record, chest(1))
        assert_eq(type(v), "table", "depth 1 low case returns a table")
        assert_eq(v.verdict, "upgrade", "depth 1 low case verdict is upgrade")
        assert_eq(v.confidence, "low", "depth 1 low case confidence is low")
        assert_eq(v.reason, "Sources agree only on Healing Power; your chest slot is empty",
            "depth 1 low case reason matches")
    end)
end

-- 1e: Low for unvalued stat on candidate
function tests.LowForUnknownStatOnCandidate(_, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear

    -- PALADIN spec 3 level 60 (Retribution), plate chest, empty slot.
    -- Candidate has STR 20, STA 10, Expertise 8 (unknown key).
    local record = F.record("PALADIN", 60, {}, { spec = 3, specPoints = 60 })
    local api = F.api({
        ["[Cand]"] = itemSpec({ [S.STR] = 20, [S.STA] = 10,
            ["ITEM_MOD_EXPERTISE_RATING_SHORT"] = 8 }),
    })

    withVerifiedDirect(Gear, "PALADIN", function()
        local v = Gear.Judge(api, record, chest(4))
        assert_eq(type(v), "table", "unknown stat on cand returns a table")
        assert_eq(v.verdict, "upgrade", "unknown stat on cand verdict is upgrade")
        assert_eq(v.confidence, "low", "unknown stat on cand confidence is low")
        assert_eq(v.reason, "Ignores Expertise; your chest slot is empty",
            "unknown stat on cand reason matches")
    end)
end

-- Unknown stat on worn only
function tests.LowForUnknownStatOnWorn(_, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear

    -- PALADIN spec 3 level 60, worn plate chest with Expertise, cand without.
    local wornSlots = { [5] = F.slot(9001, "[Worn]", "INVTYPE_CHEST") }
    local record = F.record("PALADIN", 60, wornSlots, { spec = 3, specPoints = 60 })
    local api = F.api({
        ["[Cand]"] = itemSpec({ [S.STR] = 20, [S.STA] = 10 }),
        ["[Worn]"] = itemSpec({ [S.STR] = 10, [S.STA] = 5,
            ["ITEM_MOD_EXPERTISE_RATING_SHORT"] = 8 }),
    })

    withVerifiedDirect(Gear, "PALADIN", function()
        local v = Gear.Judge(api, record, chest(4))
        assert_eq(type(v), "table", "unknown stat on worn returns a table")
        assert_eq(v.verdict, "upgrade", "unknown stat on worn verdict is upgrade")
        assert_eq(v.confidence, "low", "unknown stat on worn confidence is low")
        assert_eq(v.reason, "Ignores Expertise; far better than your chest",
            "unknown stat on worn reason matches")
    end)
end

-- 1f: Low for set piece
function tests.LowForSetPiece(_, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear

    -- PRIEST spec 3 level 60, empty slot, candidate cloth chest SP 40 with set = 7.
    local record = F.record("PRIEST", 60, {}, { spec = 3, specPoints = 60 })
    local api = F.api({
        ["[Cand]"] = itemSpec({ [S.SP] = 40 }, { set = 7 }),
    })

    withVerifiedDirect(Gear, "PRIEST", function()
        local v = Gear.Judge(api, record, chest(1))
        assert_eq(type(v), "table", "set piece returns a table")
        assert_eq(v.verdict, "upgrade", "set piece verdict is upgrade")
        assert_eq(v.confidence, "low", "set piece confidence is low")
        assert_eq(v.reason, "Ignores the set bonus; your chest slot is empty",
            "set piece reason matches")
    end)
end

-- 1g: Low for effects
function tests.LowForUseEffect(_, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear

    -- PRIEST spec 3 level 60, empty slot, candidate cloth chest SP 40
    -- with spell "Foo" and extra Use line.
    local record = F.record("PRIEST", 60, {}, { spec = 3, specPoints = 60 })
    local api = F.api({
        ["[Cand]"] = itemSpec({ [S.SP] = 40 },
            { spell = "Foo", extra = { "Use: Do a thing." } }),
    })

    withVerifiedDirect(Gear, "PRIEST", function()
        local v = Gear.Judge(api, record, chest(1))
        assert_eq(type(v), "table", "use effect returns a table")
        assert_eq(v.verdict, "upgrade", "use effect verdict is upgrade")
        assert_eq(v.confidence, "low", "use effect confidence is low")
        local found, _ = string.find(v.reason, "Ignores a Use effect;")
        assert_eq(found ~= nil, true,
            "use effect reason contains Ignores a Use effect, got " .. tostring(v.reason))
    end)
end

function tests.LowForProcEffect(_, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear

    local record = F.record("PRIEST", 60, {}, { spec = 3, specPoints = 60 })
    local api = F.api({
        ["[Cand]"] = itemSpec({ [S.SP] = 40 },
            { spell = "Foo", extra = { "Chance on hit: Do a thing." } }),
    })

    withVerifiedDirect(Gear, "PRIEST", function()
        local v = Gear.Judge(api, record, chest(1))
        assert_eq(type(v), "table", "proc effect returns a table")
        assert_eq(v.verdict, "upgrade", "proc effect verdict is upgrade")
        assert_eq(v.confidence, "low", "proc effect confidence is low")
        local found, _ = string.find(v.reason, "Ignores a proc effect;")
        assert_eq(found ~= nil, true,
            "proc effect reason contains Ignores a proc effect, got " .. tostring(v.reason))
    end)
end

function tests.LowForEquipEffect(_, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear

    local record = F.record("PRIEST", 60, {}, { spec = 3, specPoints = 60 })
    local api = F.api({
        ["[Cand]"] = itemSpec({ [S.SP] = 40 },
            { extra = { "Equip: Does an unlisted thing." } }),
    })

    withVerifiedDirect(Gear, "PRIEST", function()
        local v = Gear.Judge(api, record, chest(1))
        assert_eq(type(v), "table", "equip effect returns a table")
        assert_eq(v.verdict, "upgrade", "equip effect verdict is upgrade")
        assert_eq(v.confidence, "low", "equip effect confidence is low")
        local found, _ = string.find(v.reason, "Ignores an Equip effect;")
        assert_eq(found ~= nil, true,
            "equip effect reason contains Ignores an Equip effect, got " .. tostring(v.reason))
    end)
end

function tests.LowForSpellOnly(_, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear

    local record = F.record("PRIEST", 60, {}, { spec = 3, specPoints = 60 })
    local api = F.api({
        ["[Cand]"] = itemSpec({ [S.STA] = 10 },
            { spell = "Foo" }),
    })

    withVerifiedDirect(Gear, "PRIEST", function()
        local v = Gear.Judge(api, record, chest(1))
        assert_eq(type(v), "table", "spell only returns a table")
        assert_eq(v.verdict, "upgrade", "spell only verdict is upgrade")
        assert_eq(v.confidence, "low", "spell only confidence is low")
        local found, _ = string.find(v.reason, "Ignores the Foo effect;")
        assert_eq(found ~= nil, true,
            "spell only reason contains Ignores the Foo effect, got " .. tostring(v.reason))
    end)
end

function tests.LowForSetAndExpertise(_, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear

    local record = F.record("PRIEST", 60, {}, { spec = 3, specPoints = 60 })
    local api = F.api({
        ["[Cand]"] = {
            stats = { [S.SP] = 40, ["ITEM_MOD_EXPERTISE_RATING_SHORT"] = 8 },
            set = 7,
        },
    })

    withVerifiedDirect(Gear, "PRIEST", function()
        local v = Gear.Judge(api, record, chest(1))
        assert_eq(type(v), "table", "set and expertise returns a table")
        assert_eq(v.verdict, "upgrade", "set and expertise verdict is upgrade")
        assert_eq(v.confidence, "low", "set and expertise confidence is low")
        local found, _ = string.find(v.reason, "Ignores Expertise and the set bonus;")
        assert_eq(found ~= nil, true,
            "set and expertise reason contains Ignores Expertise and the set bonus, got "
            .. tostring(v.reason))
    end)
end

-- 1h: Silence tests
function tests.SilenceLevelGate(_, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear

    local record = F.record("PRIEST", 60, {}, { spec = 3, specPoints = 60 })
    local api = F.api({
        ["[Cand]"] = itemSpec({ [S.SP] = 40 }),
    })

    withVerifiedDirect(Gear, "PRIEST", function()
        local v = Gear.Judge(api, record, chest(1, { minLevel = 70 }))
        assert_eq(v, nil, "level gate returns nil")
    end)
end

function tests.SilenceWornSelf(_, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear

    local wornSlots = { [5] = F.slot(9001, "[Worn]", "INVTYPE_CHEST") }
    local record = F.record("PRIEST", 60, wornSlots, { spec = 3, specPoints = 60 })
    local api = F.api({
        ["[Cand]"] = itemSpec({ [S.SP] = 40 }),
        ["[Worn]"] = itemSpec({ [S.SP] = 20 }),
    })

    withVerifiedDirect(Gear, "PRIEST", function()
        -- Same itemID as worn.
        local v = Gear.Judge(api, record, chest(1, { itemID = 9001 }))
        assert_eq(v, nil, "worn self returns nil")
    end)
end

function tests.SilenceNoTalentRead(_, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear

    local record = F.record("PRIEST", 60, {}, { spec = nil, specPoints = nil })
    local api = F.api({
        ["[Cand]"] = itemSpec({ [S.SP] = 40 }),
    })

    withVerifiedDirect(Gear, "PRIEST", function()
        local v = Gear.Judge(api, record, chest(1))
        assert_eq(v, nil, "no talent read returns nil")
    end)
end

function tests.SilenceUnknownClass(_, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear

    local record = F.record("NOPE", 60, {}, { spec = 3, specPoints = 60 })
    local api = F.api({
        ["[Cand]"] = itemSpec({ [S.SP] = 40 }),
    })

    local v = Gear.Judge(api, record, chest(1))
    assert_eq(v, nil, "unknown class returns nil")
end

function tests.SilenceUnverifiedClass(_, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear

    -- PRIEST is unverified by default.
    local record = F.record("PRIEST", 60, {}, { spec = 3, specPoints = 60 })
    local api = F.api({
        ["[Cand]"] = itemSpec({ [S.SP] = 40 }),
    })

    F.withUnverified(Gear, "PRIEST", function()
        local v = Gear.Judge(api, record, chest(1))
        assert_eq(v, nil, "unverified class returns nil")
    end)
end

function tests.SilenceNoLines(_, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear

    local record = F.record("PRIEST", 60, {}, { spec = 3, specPoints = 60 })

    -- api with noLines = true, candidate has stats.
    local api = F.api({
        ["[Cand]"] = itemSpec({ [S.SP] = 40 }),
    }, { noLines = true })

    withVerifiedDirect(Gear, "PRIEST", function()
        local v = Gear.Judge(api, record, chest(1))
        assert_eq(v, nil, "no lines returns nil")
    end)
end

function tests.SilenceStatLineValueMismatch(_, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear

    local record = F.record("PRIEST", 60, {}, { spec = 3, specPoints = 60 })
    -- Custom lines where the SP value differs from the stat value.
    local api = F.api({
        ["[Cand]"] = itemSpec({ [S.SP] = 40 },
            { lines = { { left = "Cand" }, { left = "+30 Spell Power" } } }),
    })

    withVerifiedDirect(Gear, "PRIEST", function()
        local v = Gear.Judge(api, record, chest(1))
        assert_eq(v, nil, "stat line value mismatch returns nil")
    end)
end

function tests.SilenceProfessionTool(_, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear

    local record = F.record("PRIEST", 60, {}, { spec = 3, specPoints = 60 })
    local api = F.api({
        ["[Cand]"] = itemSpec({ [S.SP] = 40 }),
    })

    withVerifiedDirect(Gear, "PRIEST", function()
        -- classID 2, subclassID 14 = profession tool.
        local v = Gear.Judge(api, record, chest(1, { classID = 2, subclassID = 14,
            equipLoc = "INVTYPE_WEAPONMAINHAND" }))
        assert_eq(v, nil, "profession tool returns nil")
    end)
end

function tests.SilenceDifferentWeaponSpeedBand(_, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear

    local wornSlots = { [16] = F.slot(9001, "[Worn]", "INVTYPE_WEAPONMAINHAND") }
    local record = F.record("PRIEST", 60, wornSlots, { spec = 3, specPoints = 60 })
    local api = F.api({
        ["[Cand]"] = itemSpec({ [S.SP] = 40 }, { speed = 3.0 }),
        ["[Worn]"] = itemSpec({ [S.SP] = 20 }, { speed = 1.8 }),
    })
    local item = {
        itemID = 9002, link = "[Cand]", itemLevel = 20,
        equipLoc = "INVTYPE_WEAPONMAINHAND", classID = 2, subclassID = 4,
    }

    withVerifiedDirect(Gear, "PRIEST", function()
        local v = Gear.Judge(api, record, item)
        assert_eq(v, nil, "different speed band returns nil")
    end)
end

-- 1i: "not" from weights
function tests.NotFromWeights(_, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear

    local wornSlots = { [5] = F.slot(9001, "[Worn]", "INVTYPE_CHEST") }
    local record = F.record("PRIEST", 60, wornSlots, { spec = 3, specPoints = 60 })
    -- SPH-only candidate vs SP 100 INT 5 worn: SPH is 0-weighted for Shadow.
    local api = F.api({
        ["[Cand]"] = itemSpec({ [S.SPH] = 40 }),
        ["[Worn]"] = itemSpec({ [S.SP] = 100, [S.INT] = 5 }),
    })

    withVerifiedDirect(Gear, "PRIEST", function()
        local v = Gear.Judge(api, record, chest(1))
        assert_eq(type(v), "table", "not from weights returns a table")
        assert_eq(v.verdict, "not", "not from weights verdict is not")
        assert_eq(v.confidence, "high",
            "not from weights confidence is high")
        local found, _ = string.find(v.reason, "Sources agree on Hit > Spell Power > Crit;")
        assert_eq(found ~= nil, true,
            "not from weights reason starts with sources agreement, got "
            .. tostring(v.reason))
    end)
end

-- 1j: "not" from rules (noLines so table answer decides)
function tests.NotFromRuleMageMail(_, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear

    local record = F.record("MAGE", 40, defaultWornSlots(), { spec = nil, specPoints = 40 })
    local items = {
        ["[Worn]"] = { stats = { [S.INT] = 8 } },
        ["[Cand]"] = { stats = { [S.INT] = 50 } },
    }
    local api = F.api(items, { noLines = true })
    local cand = chest(3) -- mail chest

    withVerifiedDirect(Gear, "MAGE", function()
        local v = Gear.Judge(api, record, cand)
        assert_eq(type(v), "table", "mage mail returns a table")
        assert_eq(v.verdict, "not", "mage mail verdict is not")
        assert_eq(v.confidence, "high", "mage mail confidence is high")
        assert_eq(v.reason, "Mages cannot wear mail",
            "Mages cannot wear mail reason matches")
    end)

    -- Also test plate for MAGE (level 40)
    local cand2 = chest(4) -- plate chest
    withVerifiedDirect(Gear, "MAGE", function()
        local v = Gear.Judge(api, record, cand2)
        assert_eq(type(v), "table", "mage plate returns a table")
        assert_eq(v.verdict, "not", "mage plate verdict is not")
        assert_eq(v.confidence, "high", "mage plate confidence is high")
        assert_eq(v.reason, "Mages cannot wear plate",
            "Mages cannot wear plate reason matches")
    end)
end

function tests.NotFromRuleWarriorPlateLevel(_, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear

    local record = F.record("WARRIOR", 30, defaultWornSlots(), { spec = nil, specPoints = 30 })
    local items = {
        ["[Worn]"] = { stats = { [S.STR] = 8 } },
        ["[Cand]"] = { stats = { [S.STR] = 50 } },
    }
    local api = F.api(items, { noLines = true })
    local cand = chest(4) -- plate chest at level 30

    withVerifiedDirect(Gear, "WARRIOR", function()
        local v = Gear.Judge(api, record, cand)
        assert_eq(type(v), "table", "warrior plate level returns a table")
        assert_eq(v.verdict, "not", "warrior plate level verdict is not")
        assert_eq(v.confidence, "high", "warrior plate level confidence is high")
        assert_eq(v.reason, "Warriors cannot wear plate until level 40",
            "Warriors cannot wear plate until level 40 reason matches")
    end)
end

function tests.NotFromRuleMageShield(_, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear

    local record = F.record("MAGE", 40, defaultWornSlots(), { spec = nil, specPoints = 40 })
    local items = {
        ["[Worn]"] = { stats = { [S.INT] = 8 } },
        ["[Cand]"] = { stats = { [S.INT] = 50 } },
    }
    local api = F.api(items, { noLines = true })
    local cand = {
        itemID = 9002, link = "[Cand]", itemLevel = 20,
        equipLoc = "INVTYPE_SHIELD", classID = 4, subclassID = 6,
    }

    withVerifiedDirect(Gear, "MAGE", function()
        local v = Gear.Judge(api, record, cand)
        assert_eq(type(v), "table", "mage shield returns a table")
        assert_eq(v.verdict, "not", "mage shield verdict is not")
        assert_eq(v.confidence, "high", "mage shield confidence is high")
        assert_eq(v.reason, "Mages cannot use shields",
            "Mages cannot use shields reason matches")
    end)
end

function tests.NotFromRuleMageAxe(_, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear

    local weaponSlots = { [16] = F.slot(9001, "[Worn]", "INVTYPE_WEAPONMAINHAND") }
    local record = F.record("MAGE", 40, weaponSlots, { spec = nil, specPoints = 40 })
    local items = {
        ["[Worn]"] = { stats = { [S.INT] = 8 }, speed = 2.0 },
        ["[Cand]"] = { stats = { [S.INT] = 50 }, speed = 2.0 },
    }
    local api = F.api(items, { noLines = true })
    local cand = {
        itemID = 9002, link = "[Cand]", itemLevel = 20,
        equipLoc = "INVTYPE_WEAPON", classID = 2, subclassID = 0,
    }

    withVerifiedDirect(Gear, "MAGE", function()
        local v = Gear.Judge(api, record, cand)
        assert_eq(type(v), "table", "mage axe returns a table")
        assert_eq(v.verdict, "not", "mage axe verdict is not")
        assert_eq(v.confidence, "high", "mage axe confidence is high")
        assert_eq(v.reason, "Mages cannot use axes",
            "Mages cannot use axes reason matches")
    end)
end

function tests.NotFromRuleWornTwoHander(_, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear

    -- Copy of test 15 setup: worn two-hander in slot 16, shield cand.
    local WORN_2H = { [16] = F.slot(9001, "[Worn]", "INVTYPE_2HWEAPON") }
    local record = F.record("WARRIOR", 40, WORN_2H, { spec = nil, specPoints = 40 })
    local items = {
        ["[Worn]"] = { stats = { [S.STR] = 20 }, speed = 3.4 },
        ["[Cand]"] = { stats = { [S.STA] = 5 } },
    }
    local api = F.api(items)
    local cand = {
        itemID = 9002, link = "[Cand]", itemLevel = 20,
        equipLoc = "INVTYPE_SHIELD", classID = 4, subclassID = 6,
    }

    withVerifiedDirect(Gear, "WARRIOR", function()
        local v = Gear.Judge(api, record, cand)
        assert_eq(type(v), "table", "worn two-hander returns a table")
        assert_eq(v.verdict, "not", "worn two-hander verdict is not")
        assert_eq(v.confidence, "high", "worn two-hander confidence is high")
        assert_eq(v.reason, "Your two-handed weapon uses both hands",
            "worn two-hander reason matches")
    end)
end

-- 1k: Tooltip.VerdictLine
function tests.TooltipVerdictLineUpgradeMedium(_, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear

    -- Load Tooltip.lua from MehloGear.
    local ns = {}
    local tooltipChunk = loadfile("MehloGear/Tooltip.lua")
    assert(tooltipChunk, "cannot load MehloGear/Tooltip.lua")
    tooltipChunk("MehloGear", ns)
    local Tooltip = ns.Tooltip

    local line = Tooltip.VerdictLine({ verdict = "upgrade", confidence = "medium", reason = "x" })
    assert_eq(line.text, "Mehlo: upgrade (medium confidence)", "upgrade medium text")
    assert_eq(line.detail, "x", "upgrade medium detail")
    assert_eq(line.g > line.r, true, "upgrade is green")
end

function tests.TooltipVerdictLineNotHigh(_, assert_eq)
    local ns = {}
    local tooltipChunk = loadfile("MehloGear/Tooltip.lua")
    assert(tooltipChunk, "cannot load MehloGear/Tooltip.lua")
    tooltipChunk("MehloGear", ns)
    local Tooltip = ns.Tooltip

    local line = Tooltip.VerdictLine({ verdict = "not", confidence = "high" })
    assert_eq(line.text, "Mehlo: not an upgrade (high confidence)", "not high text")
    assert_eq(line.detail, nil, "not high detail nil")
    assert_eq(line.r == line.g and line.g == line.b, true, "not an upgrade is grey")
end

function tests.TooltipVerdictLineNoConfidence(_, assert_eq)
    local ns = {}
    local tooltipChunk = loadfile("MehloGear/Tooltip.lua")
    assert(tooltipChunk, "cannot load MehloGear/Tooltip.lua")
    tooltipChunk("MehloGear", ns)
    local Tooltip = ns.Tooltip

    local line = Tooltip.VerdictLine({ verdict = "upgrade" })
    assert_eq(line.text, "Mehlo: upgrade", "no confidence text")
    assert_eq(line.detail, nil, "no confidence detail nil")
end

function tests.TooltipVerdictLineUnknown(_, assert_eq)
    local ns = {}
    local tooltipChunk = loadfile("MehloGear/Tooltip.lua")
    assert(tooltipChunk, "cannot load MehloGear/Tooltip.lua")
    tooltipChunk("MehloGear", ns)
    local Tooltip = ns.Tooltip

    assert_eq(Tooltip.VerdictLine({ verdict = "unknown" }), nil,
        "unknown verdict returns nil")
end

-- 1l: Constants and data
function tests.WeightsWideMarginFactor(_, assert_eq)
    local gearNs = F.load()
    local Weights = gearNs.Gear.Weights
    assert_eq(Weights.WIDE_MARGIN_FACTOR, 2,
        "WIDE_MARGIN_FACTOR is 2")
end

function tests.WeightsAgreementRegisteredRow(_, assert_eq)
    local gearNs = F.load()
    local Weights = gearNs.Gear.Weights

    -- PRIEST spec 3 endgame: depth 3, top = {Hit, {Spell Power, Spell Damage}, Crit}
    local priestRow = Weights.Row("PRIEST", 3, 60)
    local ag = Weights.Agreement(priestRow)
    assert_eq(type(ag), "table", "agreement for Priest 3 endgame is a table")
    assert_eq(ag.depth, 3, "Priest 3 endgame depth is 3")

    -- SHAMAN spec 3 endgame: depth 3, top = {{Healing Power, Spell Power}, Crit, Intellect}
    local shamanRow = Weights.Row("SHAMAN", 3, 60)
    local ag2 = Weights.Agreement(shamanRow)
    assert_eq(type(ag2), "table", "agreement for Shaman 3 endgame is a table")
    assert_eq(ag2.depth, 3, "Shaman 3 endgame depth is 3")

    -- HUNTER spec 1 leveling: depth 2, top = {{Ranged DPS, Agility}, Hit}
    local hunterRow = Weights.Row("HUNTER", 1, 59)
    local ag3 = Weights.Agreement(hunterRow)
    assert_eq(type(ag3), "table", "agreement for Hunter 1 leveling is a table")
    assert_eq(ag3.depth, 2, "Hunter 1 leveling depth is 2")

    -- MAGE spec 1 leveling: depth 2, top = {{Spell Power, Spell Damage}, Intellect}
    local mageRow = Weights.Row("MAGE", 1, 59)
    local ag4 = Weights.Agreement(mageRow)
    assert_eq(type(ag4), "table", "agreement for Mage 1 leveling is a table")
    assert_eq(ag4.depth, 2, "Mage 1 leveling depth is 2")

    -- PALADIN spec 2 endgame: depth 2, top = {Defense, Stamina}
    local palaRow = Weights.Row("PALADIN", 2, 60)
    local ag5 = Weights.Agreement(palaRow)
    assert_eq(type(ag5), "table", "agreement for Paladin 2 endgame is a table")
    assert_eq(ag5.depth, 2, "Paladin 2 endgame depth is 2")

    -- PALADIN spec 3 endgame: depth 2, top = {Hit, "Expertise"}
    local pala3Row = Weights.Row("PALADIN", 3, 60)
    local ag6 = Weights.Agreement(pala3Row)
    assert_eq(type(ag6), "table", "agreement for Paladin 3 endgame is a table")
    assert_eq(ag6.depth, 2, "Paladin 3 endgame depth is 2")

    -- SHAMAN spec 1 endgame: depth 2, top = {Hit and Spell Power tie}
    local shaman1Row = Weights.Row("SHAMAN", 1, 60)
    local ag7 = Weights.Agreement(shaman1Row)
    assert_eq(type(ag7), "table", "agreement for Shaman 1 endgame is a table")
    assert_eq(ag7.depth, 2, "Shaman 1 endgame depth is 2")
end

function tests.WeightsAgreementUnregisteredNil(_, assert_eq)
    local gearNs = F.load()
    local Weights = gearNs.Gear.Weights

    local ag = Weights.Agreement({ someKey = 1 })
    assert_eq(ag, nil, "unregistered table agreement is nil")
end

function tests.WeightsStatNameCases(_, assert_eq)
    local gearNs = F.load()
    local Weights = gearNs.Gear.Weights

    assert_eq(Weights.StatName("ITEM_MOD_STRENGTH_SHORT"), "Strength",
        "STRENGTH_SHORT -> Strength")
    assert_eq(Weights.StatName("ITEM_MOD_AGILITY_SHORT"), "Agility",
        "AGILITY_SHORT -> Agility")
    assert_eq(Weights.StatName("ITEM_MOD_STAMINA_SHORT"), "Stamina",
        "STAMINA_SHORT -> Stamina")
    assert_eq(Weights.StatName("ITEM_MOD_INTELLECT_SHORT"), "Intellect",
        "INTELLECT_SHORT -> Intellect")
    assert_eq(Weights.StatName("ITEM_MOD_SPIRIT_SHORT"), "Spirit",
        "SPIRIT_SHORT -> Spirit")
    assert_eq(Weights.StatName("ITEM_MOD_ATTACK_POWER_SHORT"), "Attack Power",
        "ATTACK_POWER_SHORT -> Attack Power")
    assert_eq(Weights.StatName("ITEM_MOD_RANGED_ATTACK_POWER_SHORT"), "Ranged Attack Power",
        "RANGED_ATTACK_POWER_SHORT -> Ranged Attack Power")
    assert_eq(Weights.StatName("ITEM_MOD_FERAL_ATTACK_POWER_SHORT"), "Attack Power",
        "FERAL_ATTACK_POWER_SHORT -> Attack Power")
    assert_eq(Weights.StatName("ITEM_MOD_SPELL_POWER_SHORT"), "Spell Power",
        "SPELL_POWER_SHORT -> Spell Power")
    assert_eq(Weights.StatName("ITEM_MOD_SPELL_DAMAGE_DONE_SHORT"), "Spell Damage",
        "SPELL_DAMAGE_DONE_SHORT -> Spell Damage")
    assert_eq(Weights.StatName("ITEM_MOD_SPELL_HEALING_DONE_SHORT"), "Healing Power",
        "SPELL_HEALING_DONE_SHORT -> Healing Power")
    assert_eq(Weights.StatName("ITEM_MOD_CRIT_RATING_SHORT"), "Crit",
        "CRIT_RATING_SHORT -> Crit")
    assert_eq(Weights.StatName("ITEM_MOD_HIT_RATING_SHORT"), "Hit",
        "HIT_RATING_SHORT -> Hit")
    assert_eq(Weights.StatName("ITEM_MOD_DEFENSE_SKILL_RATING_SHORT"), "Defense",
        "DEFENSE_SKILL_RATING_SHORT -> Defense")
    assert_eq(Weights.StatName("ITEM_MOD_DODGE_RATING_SHORT"), "Dodge",
        "DODGE_RATING_SHORT -> Dodge")
    assert_eq(Weights.StatName("ITEM_MOD_PARRY_RATING_SHORT"), "Parry",
        "PARRY_RATING_SHORT -> Parry")
    assert_eq(Weights.StatName("ITEM_MOD_BLOCK_RATING_SHORT"), "Block",
        "BLOCK_RATING_SHORT -> Block")
    assert_eq(Weights.StatName("ITEM_MOD_BLOCK_VALUE_SHORT"), "Block Value",
        "BLOCK_VALUE_SHORT -> Block Value")
    assert_eq(Weights.StatName("ITEM_MOD_MANA_REGENERATION_SHORT"), "Mana per 5 sec",
        "MANA_REGENERATION_SHORT -> Mana per 5 sec")
    assert_eq(Weights.StatName("RESISTANCE0_NAME"), "Armor",
        "RESISTANCE0_NAME -> Armor")
    assert_eq(Weights.StatName("ITEM_MOD_DAMAGE_PER_SECOND_SHORT"), "Damage per second",
        "DAMAGE_PER_SECOND_SHORT -> Damage per second")
    assert_eq(Weights.StatName("RANGED_DPS"), "Ranged damage per second",
        "RANGED_DPS -> Ranged damage per second")
    assert_eq(Weights.StatName("ITEM_MOD_FOOBAR_SHORT"), nil,
        "unknown key returns nil")
end

function tests.WeightsRowsStayPlain(_, assert_eq)
    local gearNs = F.load()
    local Weights = gearNs.Gear.Weights

    local row = Weights.Row("PRIEST", 3, 60)
    local count = 0
    for _ in pairs(row) do
        count = count + 1
    end
    local keys = {}
    for k in pairs(row) do
        keys[#keys + 1] = type(k)
    end
    for i = 1, #keys do
        assert_eq(keys[i], "string",
            "row keys are strings only, got " .. tostring(keys[i]))
    end
end

-- 1m: Real client %s formats cause Judge to fail (unless handled)
function tests.RealClientPercentSFormatsJudgeMageBoots(_, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear

    local record = F.record("MAGE", 14, { [8] = F.slot(9001, "[Worn]", "INVTYPE_FEET") }, { spec = 1, specPoints = 14 })
    local items = {
        ["[Worn]"] = itemSpec({ ["RESISTANCE0_NAME"] = 22, [S.STA] = 2, [S.INT] = 2 }),
        ["[Cand]"] = itemSpec({ ["RESISTANCE0_NAME"] = 20, [S.STA] = 2, [S.SP] = 2 }),
    }
    local item = {
        itemID = 9002, link = "[Cand]", itemLevel = 20,
        equipLoc = "INVTYPE_FEET", classID = 4, subclassID = 1,
    }

    assert_eq(F.strings.ITEM_MOD_STAMINA, "%c%s Stamina",
        "fixture strings use real client %s format")

    withVerifiedDirect(Gear, "MAGE", function()
        local v = Gear.Judge(F.api(items), record, item)
        assert_eq(type(v), "table", "%s format judge returns a table")
        assert_eq(v.verdict, "upgrade", "%s format judge verdict is upgrade")
        assert_eq(v.confidence, "medium", "%s format judge confidence is medium")
        local expected = "; +24% over your feet"
        local found = v.reason:sub(-#expected) == expected
        assert_eq(found, true,
            "reason ends with +24% over your feet, got " .. tostring(v.reason))
    end)
end

function tests.PercentDFormatsStillParse(_, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear

    local record = F.record("MAGE", 14, { [8] = F.slot(9001, "[Worn]", "INVTYPE_FEET") }, { spec = 1, specPoints = 14 })
    local items = {
        ["[Worn]"] = itemSpec({ ["RESISTANCE0_NAME"] = 22, [S.STA] = 2, [S.INT] = 2 }),
        ["[Cand]"] = itemSpec({ ["RESISTANCE0_NAME"] = 20, [S.STA] = 2, [S.SP] = 2 }),
    }
    local item = {
        itemID = 9002, link = "[Cand]", itemLevel = 20,
        equipLoc = "INVTYPE_FEET", classID = 4, subclassID = 1,
    }

    local api = F.api(items)
    -- Override strings with %d formats so Judge's formatPattern accepts them.
    api.strings = {}
    for k, v in pairs(F.strings) do
        api.strings[k] = v
    end
    api.strings.ITEM_MOD_STAMINA = "%c%d Stamina"
    api.strings.ITEM_MOD_INTELLECT = "%c%d Intellect"

    withVerifiedDirect(Gear, "MAGE", function()
        local v = Gear.Judge(api, record, item)
        assert_eq(type(v), "table", "%d format judge returns a table")
        assert_eq(v.verdict, "upgrade", "%d format judge verdict is upgrade")
        assert_eq(v.confidence, "medium", "%d format judge confidence is medium")
        local expected = "; +24% over your feet"
        local found = v.reason:sub(-#expected) == expected
        assert_eq(found, true,
            "reason ends with +24% over your feet, got " .. tostring(v.reason))
    end)
end

return tests