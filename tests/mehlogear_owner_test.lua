local _ = ...

-- Owner tests: agreement rows ruled by the owner carry `owner = true` as
-- data, and verdict reasons say "Your ruling" for them instead of
-- "Sources agree".

local F = loadfile("tests/mehlogear_fixture.lua")()

-- Key short names.
local S = {
    HIT = "ITEM_MOD_HIT_RATING_SHORT",
    AGI = "ITEM_MOD_AGILITY_SHORT",
    SP = "ITEM_MOD_SPELL_POWER_SHORT",
    INT = "ITEM_MOD_INTELLECT_SHORT",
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

-- Owner-ruled rows carry owner = true as data.
function tests.OwnerRowsCarryTheOwnerFlag(_, assert_eq)
    local gearNs = F.load()
    local Weights = gearNs.Gear.Weights

    -- Level 60 is the endgame band, 30 is the leveling band.
    local rows = {
        { "ROGUE", 1, 60 },
        { "ROGUE", 1, 30 },
        { "PRIEST", 3, 30 },
        { "WARRIOR", 1, 30 },
        { "PALADIN", 3, 30 },
        { "DRUID", 2, 30 },
        { "SHAMAN", 2, 30 },
    }
    for _, r in ipairs(rows) do
        local ag = Weights.Agreement(Weights.Row(r[1], r[2], r[3]))
        assert_eq(ag.owner, true,
            string.format("%s spec %d level %d carries owner = true",
                r[1], r[2], r[3]))
    end
end

-- Sourced rows do not carry the owner flag.
function tests.SourcedRowsDoNotCarryTheOwnerFlag(_, assert_eq)
    local gearNs = F.load()
    local Weights = gearNs.Gear.Weights

    local rows = {
        { "PRIEST", 3, 60 },
        { "PALADIN", 3, 60 },
        { "MAGE", 1, 30 },
        { "HUNTER", 1, 30 },
        { "SHAMAN", 1, 60 },
    }
    for _, r in ipairs(rows) do
        local ag = Weights.Agreement(Weights.Row(r[1], r[2], r[3]))
        assert_eq(ag.owner, nil,
            string.format("%s spec %d level %d has owner = nil",
                r[1], r[2], r[3]))
    end
end

-- Owner row verdict reason says "Your ruling".
function tests.OwnerRowVerdictSaysYourRuling(_, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear

    local wornSlots = defaultWornSlots()
    local record = F.record("ROGUE", 60, wornSlots, { spec = 1, specPoints = 60 })
    local api = F.api({
        ["[Cand]"] = itemSpec({ [S.AGI] = 40, [S.HIT] = 10 }),
        ["[Worn]"] = itemSpec({ [S.AGI] = 20, [S.HIT] = 5 }),
    })

    withVerifiedDirect(Gear, "ROGUE", function()
        local v = Gear.Judge(api, record, chest(2))
        assert_eq(v.verdict, "upgrade", "owner case verdict is upgrade")
        assert_eq(v.reason, "Your ruling: Hit > Agility > Crit; far better than your chest",
            "owner case reason says Your ruling")
    end)
end

-- Owner tie row verdict reason starts with "Your ruling" joined with "and".
function tests.OwnerTieRowVerdictSaysYourRulingWithAnd(_, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear

    local wornSlots = defaultWornSlots()
    local record = F.record("WARRIOR", 30, wornSlots, { spec = 1, specPoints = 30 })
    local api = F.api({
        ["[Cand]"] = itemSpec({ ["ITEM_MOD_STRENGTH_SHORT"] = 40 }),
        ["[Worn]"] = itemSpec({ ["ITEM_MOD_STRENGTH_SHORT"] = 20 }),
    })

    withVerifiedDirect(Gear, "WARRIOR", function()
        local v = Gear.Judge(api, record, chest(2))
        assert_eq(type(v), "table", "owner tie case returns a table")
        local prefix = "Your ruling: Damage per second > Strength and Attack Power;"
        assert_eq(string.sub(v.reason, 1, #prefix) == prefix, true,
            "owner tie case reason starts with Your ruling prefix")
    end)
end

-- Sourced row verdict still says "Sources agree".
function tests.SourcedRowVerdictStillSaysSourcesAgree(_, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear

    local wornSlots = defaultWornSlots()
    local record = F.record("PRIEST", 60, wornSlots, { spec = 3, specPoints = 60 })
    local api = F.api({
        ["[Cand]"] = itemSpec({ [S.SP] = 40, [S.INT] = 10 }),
        ["[Worn]"] = itemSpec({ [S.SP] = 20, [S.INT] = 5 }),
    })

    withVerifiedDirect(Gear, "PRIEST", function()
        local v = Gear.Judge(api, record, chest(1))
        assert_eq(v.verdict, "upgrade", "sourced case verdict is upgrade")
        assert_eq(v.reason, "Sources agree on Hit > Spell Power > Crit; far better than your chest",
            "sourced case reason says Sources agree")
    end)
end

return tests
