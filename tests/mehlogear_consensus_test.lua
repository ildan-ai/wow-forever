local _ = ...

-- Consensus ledger: the per class and talent tree weight rows agreed with
-- the sources, pinned here before the band aware Weights.Row exists.  The
-- rows are keyed "CLASS:tree:band"; each entry lists the ordered tiers
-- (each tier is a list of stat keys that share the same rank), the keys
-- that must weigh exactly 0, and optional strict pairs (first > second).

local F = loadfile("tests/mehlogear_fixture.lua")()

-- Shorthand for stat keys.
local S = {
    HIT = "ITEM_MOD_HIT_RATING_SHORT",
    CRIT = "ITEM_MOD_CRIT_RATING_SHORT",
    INT = "ITEM_MOD_INTELLECT_SHORT",
    SPI = "ITEM_MOD_SPIRIT_SHORT",
    AGI = "ITEM_MOD_AGILITY_SHORT",
    SP = "ITEM_MOD_SPELL_POWER_SHORT",
    SPD = "ITEM_MOD_SPELL_DAMAGE_DONE_SHORT",
    SPH = "ITEM_MOD_SPELL_HEALING_DONE_SHORT",
    RDPS = "RANGED_DPS",
    STA = "ITEM_MOD_STAMINA_SHORT",
    DEF = "ITEM_MOD_DEFENSE_SKILL_RATING_SHORT",
    DPS = "ITEM_MOD_DAMAGE_PER_SECOND_SHORT",
    STR = "ITEM_MOD_STRENGTH_SHORT",
    AP = "ITEM_MOD_ATTACK_POWER_SHORT",
    FAP = "ITEM_MOD_FERAL_ATTACK_POWER_SHORT",
}

local ALL_NINE = {
    "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST",
    "SHAMAN", "MAGE", "WARLOCK", "DRUID",
}

-- The band switch: below this level selects the leveling row, at or above
-- it the endgame row.
local BAND_LEVEL = { leveling = 59, endgame = 60 }

-- Owner rulings to the three-publisher bar, keyed by row: the Rogue endgame
-- rows, the Rogue leveling rows, and the Shadow, Arms, Retribution, Feral
-- and Enhancement leveling rows.
local ROGUE_EXCEPTION = "Owner ruling: Hit > Agility > Crit with weapon damage and Expertise set aside; no three-publisher agreement"
local ROGUE_LEVELING_EXCEPTION = "Owner ruling: Crit > Agility > Attack Power and Strength while leveling; only one guide ranks leveling stats for Rogues on this ruleset"
local SHADOW_LEVELING_EXCEPTION = "Owner ruling: Intellect, Spell Power and Spell Damage > Stamina and Spirit while leveling; only one guide ranks leveling stats for Shadow Priests on this ruleset"
local ARMS_LEVELING_EXCEPTION = "Owner ruling: weapon DPS > Strength and Attack Power > Stamina > Agility while leveling; only one guide ranks leveling stats for Arms Warriors on this ruleset"
local RETRIBUTION_LEVELING_EXCEPTION = "Owner ruling: Strength and Attack Power > Stamina > Spell Power > Intellect while leveling; only one guide ranks leveling stats for Retribution Paladins on this ruleset"
local FERAL_LEVELING_EXCEPTION = "Owner ruling: Strength, Agility and Attack Power > Stamina, Intellect and Spirit while leveling; only one guide ranks leveling stats for Feral Druids on this ruleset"
local ENHANCEMENT_LEVELING_EXCEPTION = "Owner ruling: Hit > Strength > Intellect > Crit while leveling; only one guide ranks leveling stats for Enhancement Shamans on this ruleset"
local OWNER_EXCEPTION_ROWS = {
    ["ROGUE:1:endgame"] = ROGUE_EXCEPTION,
    ["ROGUE:2:endgame"] = ROGUE_EXCEPTION,
    ["ROGUE:3:endgame"] = ROGUE_EXCEPTION,
    ["ROGUE:1:leveling"] = ROGUE_LEVELING_EXCEPTION,
    ["ROGUE:2:leveling"] = ROGUE_LEVELING_EXCEPTION,
    ["ROGUE:3:leveling"] = ROGUE_LEVELING_EXCEPTION,
    ["PRIEST:3:leveling"] = SHADOW_LEVELING_EXCEPTION,
    ["WARRIOR:1:leveling"] = ARMS_LEVELING_EXCEPTION,
    ["PALADIN:3:leveling"] = RETRIBUTION_LEVELING_EXCEPTION,
    ["DRUID:2:leveling"] = FERAL_LEVELING_EXCEPTION,
    ["SHAMAN:2:leveling"] = ENHANCEMENT_LEVELING_EXCEPTION,
}

local PINNED = {
    ["DRUID:3:endgame"] = {
        tiers = { { S.SPH, S.SP }, { S.INT }, { S.SPI } },
        depth = 3,
        top = { S.SPH, S.INT, S.SPI },
        zeros = { [S.HIT] = true, [S.SPD] = true },
        publishers = { "Method", "Conquest Capped", "Icy Veins/wow.gg" },
    },
    ["PRIEST:3:endgame"] = {
        tiers = { { S.HIT }, { S.SP, S.SPD }, { S.CRIT } },
        depth = 3,
        top = { S.HIT, S.SP, S.CRIT },
        zeros = { [S.SPH] = true },
        pairs = { { S.INT, S.SPI } },
        publishers = { "Warcraft Tavern", "Icy Veins/wow.gg", "Conquest Capped", "Method", "Mobalytics" },
    },
    ["SHAMAN:3:endgame"] = {
        tiers = { { S.SPH, S.SP }, { S.CRIT }, { S.INT } },
        depth = 3,
        top = { S.SPH, S.CRIT, S.INT },
        zeros = { [S.HIT] = true, [S.SPD] = true },
        publishers = { "Icy Veins/wow.gg", "Conquest Capped", "Method" },
    },
    ["HUNTER:1:leveling"] = {
        tiers = { { S.RDPS, S.AGI }, { S.HIT } },
        depth = 2,
        top = { { S.RDPS, S.AGI } },
        publishers = { "wow.gg", "Warcraft Tavern", "wowhandbook", "Mobalytics" },
    },
    ["MAGE:1:leveling"] = {
        tiers = { { S.SP, S.SPD }, { S.INT } },
        depth = 2,
        top = { S.SP, S.INT },
        publishers = { "Warcraft Tavern", "Method", "Kami-labs" },
    },
    ["MAGE:2:leveling"] = {
        tiers = { { S.SP, S.SPD }, { S.INT } },
        depth = 2,
        top = { S.SP, S.INT },
        publishers = { "Warcraft Tavern", "Method", "Kami-labs" },
    },
    ["MAGE:3:leveling"] = {
        tiers = { { S.SP, S.SPD }, { S.INT } },
        depth = 2,
        top = { S.SP, S.INT },
        publishers = { "Warcraft Tavern", "Method", "Kami-labs" },
    },
    ["PALADIN:2:endgame"] = {
        tiers = { { S.DEF }, { S.STA } },
        depth = 2,
        top = { S.DEF, S.STA },
        publishers = { "Method", "wowhandbook", "Mobalytics" },
    },
    ["PALADIN:3:endgame"] = {
        tiers = { { S.HIT } },
        depth = 2,
        top = { S.HIT, "Expertise" },
        note = "second stat Expertise has no stat key yet",
        zeros = {},
        positive = { S.INT, S.STR },
        publishers = { "Icy Veins/wow.gg", "Method", "Wowhead" },
    },
    ["SHAMAN:1:endgame"] = {
        tiers = { { S.HIT, S.SP, S.SPD } },
        depth = 2,
        top = { { S.HIT, S.SP } },
        zeros = { [S.SPH] = true },
        publishers = { "Icy Veins/wow.gg", "Conquest Capped", "Method", "Mobalytics", "RankedBoost" },
    },
    ["WARRIOR:3:endgame"] = {
        tiers = { { S.STA } },
        depth = 1,
        top = { S.STA },
        publishers = { "Icy Veins/wow.gg", "Method", "Mobalytics" },
    },
    ["PRIEST:1:endgame"] = {
        tiers = { { S.SPH, S.SP } },
        depth = 1,
        top = { S.SPH },
        publishers = { "Warcraft Tavern", "Icy Veins/wow.gg", "Conquest Capped" },
    },
    ["PRIEST:2:endgame"] = {
        tiers = { { S.SPH, S.SP } },
        depth = 1,
        top = { S.SPH },
        publishers = { "Icy Veins/wow.gg", "Conquest Capped", "Method" },
    },
    ["WARLOCK:1:leveling"] = {
        tiers = { { S.SP, S.SPD } },
        depth = 1,
        top = { S.SP },
        publishers = { "Warcraft Tavern", "Method", "wow.gg" },
    },
    ["WARLOCK:2:leveling"] = {
        tiers = { { S.SP, S.SPD } },
        depth = 1,
        top = { S.SP },
        publishers = { "Warcraft Tavern", "Method", "wow.gg" },
    },
    ["WARLOCK:3:leveling"] = {
        tiers = { { S.SP, S.SPD } },
        depth = 1,
        top = { S.SP },
        publishers = { "Warcraft Tavern", "Method", "wow.gg" },
    },
    ["SHAMAN:1:leveling"] = {
        tiers = { { S.SP, S.SPD } },
        depth = 1,
        top = { S.SP },
        publishers = { "Icy Veins", "Mobalytics", "Warcraft Tavern" },
    },
    ["ROGUE:1:endgame"] = {
        tiers = { { S.HIT }, { S.AGI }, { S.CRIT } },
        depth = 3,
        top = { S.HIT, S.AGI, S.CRIT },
        zeros = {},
        publishers = { "Ranked Boost" },
        exception = ROGUE_EXCEPTION,
        positive = { S.AGI },
    },
    ["ROGUE:2:endgame"] = {
        tiers = { { S.HIT }, { S.AGI }, { S.CRIT } },
        depth = 3,
        top = { S.HIT, S.AGI, S.CRIT },
        zeros = {},
        publishers = { "Ranked Boost" },
        exception = ROGUE_EXCEPTION,
        positive = { S.AGI },
    },
    ["ROGUE:3:endgame"] = {
        tiers = { { S.HIT }, { S.AGI }, { S.CRIT } },
        depth = 3,
        top = { S.HIT, S.AGI, S.CRIT },
        zeros = {},
        publishers = { "Ranked Boost" },
        exception = ROGUE_EXCEPTION,
        positive = { S.AGI },
    },
    ["ROGUE:1:leveling"] = {
        tiers = { { S.CRIT }, { S.AGI } },
        depth = 2,
        top = { S.CRIT, S.AGI },
        zeros = {},
        publishers = { "Warcraft Tavern" },
        exception = ROGUE_LEVELING_EXCEPTION,
        positive = { S.AGI },
    },
    ["ROGUE:2:leveling"] = {
        tiers = { { S.CRIT }, { S.AGI } },
        depth = 2,
        top = { S.CRIT, S.AGI },
        zeros = {},
        publishers = { "Warcraft Tavern" },
        exception = ROGUE_LEVELING_EXCEPTION,
        positive = { S.AGI },
    },
    ["ROGUE:3:leveling"] = {
        tiers = { { S.CRIT }, { S.AGI } },
        depth = 2,
        top = { S.CRIT, S.AGI },
        zeros = {},
        publishers = { "Warcraft Tavern" },
        exception = ROGUE_LEVELING_EXCEPTION,
        positive = { S.AGI },
    },
    ["PRIEST:3:leveling"] = {
        tiers = { { S.INT, S.SP, S.SPD }, { S.STA, S.SPI } },
        depth = 5,
        top = { { S.INT, S.SP, S.SPD }, { S.STA, S.SPI } },
        zeros = { [S.SPH] = true },
        publishers = { "Warcraft Tavern" },
        exception = SHADOW_LEVELING_EXCEPTION,
        positive = { S.INT },
    },
    ["WARRIOR:1:leveling"] = {
        tiers = { { S.DPS }, { S.STR, S.AP } },
        depth = 3,
        top = { S.DPS, { S.STR, S.AP } },
        zeros = {},
        publishers = { "Warcraft Tavern" },
        exception = ARMS_LEVELING_EXCEPTION,
        positive = { S.STR },
    },
    ["PALADIN:3:leveling"] = {
        tiers = { { S.STR, S.AP }, { S.STA } },
        depth = 3,
        top = { { S.STR, S.AP }, S.STA },
        zeros = {},
        publishers = { "Warcraft Tavern" },
        exception = RETRIBUTION_LEVELING_EXCEPTION,
        positive = { S.STR },
    },
    ["DRUID:2:leveling"] = {
        tiers = { { S.STR, S.AGI, S.AP, S.FAP }, { S.STA, S.INT, S.SPI } },
        depth = 7,
        top = { { S.STR, S.AGI, S.AP, S.FAP }, { S.STA, S.INT, S.SPI } },
        zeros = { [S.DPS] = true },
        publishers = { "Warcraft Tavern" },
        exception = FERAL_LEVELING_EXCEPTION,
        positive = { S.AGI },
    },
    ["SHAMAN:2:leveling"] = {
        tiers = { { S.HIT }, { S.STR } },
        depth = 2,
        top = { S.HIT, S.STR },
        zeros = {},
        publishers = { "Warcraft Tavern" },
        exception = ENHANCEMENT_LEVELING_EXCEPTION,
        positive = { S.HIT },
    },
}

local tests = {}

-- Sets verified directly on Weights.CLASSES and restores it afterwards,
-- rethrowing any error (see the helper in tests/mehlogear_ui_test.lua).
-- F.withVerified is deliberately not used: the shared fixture will swap
-- Weights.Row for legacy rows later, so this suite must control the
-- verified flag itself.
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

-- Splits a "CLASS:tree:band" ledger key into its parts.
local function parseKey(key)
    return key:match("^(%a+):(%d+):(%a+)$")
end

-- Minimum and maximum weight among a tier's keys.
local function tierBounds(keys, row)
    local lo, hi
    for i = 1, #keys do
        local w = row[keys[i]]
        if lo == nil or w < lo then
            lo = w
        end
        if hi == nil or w > hi then
            hi = w
        end
    end
    return lo, hi
end

-- Checks one pinned row against its ledger entry: every weight is a
-- non-negative number, tiers descend strictly, tier keys are positive,
-- unnamed keys stay below the last tier, zero keys are exactly 0, and the
-- extra strict pairs hold.
local function checkRow(row, pinned, name, assert_eq)
    for key, w in pairs(row) do
        assert_eq(type(w) == "number" and w >= 0, true,
            name .. ": " .. key .. " is a non-negative number")
    end

    local tiers = pinned.tiers
    for ti = 1, #tiers - 1 do
        local loCurrent = tierBounds(tiers[ti], row)
        local hiNext = select(2, tierBounds(tiers[ti + 1], row))
        assert_eq(loCurrent > hiNext, true,
            name .. ": tier " .. ti .. " above tier " .. (ti + 1))
    end

    local named = {}
    for ti = 1, #tiers do
        local lo, hi = tierBounds(tiers[ti], row)
        assert_eq(lo > 0 and hi > 0, true,
            name .. ": every tier " .. ti .. " key has a positive weight")
        for ki = 1, #tiers[ti] do
            named[tiers[ti][ki]] = true
        end
    end

    local lastLo = tierBounds(tiers[#tiers], row)
    for key, w in pairs(row) do
        if not named[key] then
            -- Weapon DPS is weighted per DPS point on its own scale, so
            -- skip S.DPS and S.RDPS here unless they appear in a tier.
            if key == S.DPS or key == S.RDPS then
                -- fall through
            else
                assert_eq(w < lastLo, true,
                    name .. ": " .. key .. " is below the last tier")
            end
        end
    end

    -- If pinned.positive exists, every listed key must have weight > 0.
    for pi = 1, #(pinned.positive or {}) do
        local pk = pinned.positive[pi]
        assert_eq(row[pk] > 0, true,
            name .. ": positive key " .. pk .. " has weight > 0")
    end

    for key in pairs(pinned.zeros or {}) do
        assert_eq(row[key], 0, name .. ": " .. key .. " weighs 0")
    end

    for pi = 1, #(pinned.pairs or {}) do
        local pair = pinned.pairs[pi]
        assert_eq(row[pair[1]] > row[pair[2]], true,
            name .. ": " .. pair[1] .. " above " .. pair[2])
    end
end

-- A chest candidate table for Gear.Judge.
local function chest(subclassID)
    return {
        itemID = 9002,
        link = "[Cand]",
        itemLevel = 20,
        equipLoc = "INVTYPE_CHEST",
        classID = 4,
        subclassID = subclassID,
    }
end

-- 1: ConsensusRowSetIsExactlyThePinnedRows
function tests.ConsensusRowSetIsExactlyThePinnedRows(_, assert_eq)
    local gearNs = F.load()
    local Weights = gearNs.Gear.Weights
    for ci = 1, #ALL_NINE do
        local class = ALL_NINE[ci]
        for tree = 1, 3 do
            for band, level in pairs(BAND_LEVEL) do
                local pinned = PINNED[class .. ":" .. tree .. ":" .. band]
                local row = Weights.Row(class, tree, level)
                assert_eq(row ~= nil, pinned ~= nil,
                    class .. " tree " .. tree .. " " .. band
                        .. " row presence matches the ledger")
                if pinned ~= nil then
                    assert_eq(type(row), "table",
                        class .. " tree " .. tree .. " " .. band
                            .. " returns a row table")
                end
            end
        end
    end
end

-- 2: ConsensusRowsFollowTheLedgerOrder
function tests.ConsensusRowsFollowTheLedgerOrder(_, assert_eq)
    local gearNs = F.load()
    local Weights = gearNs.Gear.Weights
    for key, pinned in pairs(PINNED) do
        local class, tree, band = parseKey(key)
        local row = Weights.Row(class, tonumber(tree), BAND_LEVEL[band])
        assert_eq(type(row), "table", key .. " has a row")
        checkRow(row, pinned, key, assert_eq)
    end
end

-- 3: ConsensusBandSwitchesAtSixty
function tests.ConsensusBandSwitchesAtSixty(_, assert_eq)
    local gearNs = F.load()
    local Weights = gearNs.Gear.Weights
    assert_eq(Weights.ENDGAME_LEVEL, 60, "the endgame band starts at 60")
    assert_eq(type(Weights.Row("HUNTER", 1, 59)), "table",
        "HUNTER 1 has a leveling row at 59")
    assert_eq(Weights.Row("HUNTER", 1, 60), nil,
        "HUNTER 1 has no endgame row at 60")
    -- PRIEST 3 now has a leveling row at 59 and keeps its endgame row.
    assert_eq(type(Weights.Row("PRIEST", 3, 59)), "table",
        "PRIEST 3 has a leveling row at 59")
    assert_eq(type(Weights.Row("PRIEST", 3, 60)), "table",
        "PRIEST 3 has an endgame row at 60")
    assert_eq(type(Weights.Row("PRIEST", 3, 70)), "table",
        "PRIEST 3 keeps the endgame row above 60")
    assert_eq(Weights.Row("SHAMAN", 3, 59), nil,
        "SHAMAN 3 has no leveling row at 59")

    assert_eq(type(Weights.Row("MAGE", 1, 59)), "table",
        "MAGE 1 has a leveling row at 59")
    assert_eq(Weights.Row("MAGE", 1, 60), nil,
        "MAGE 1 has no endgame row at 60")
    assert_eq(type(Weights.Row("PALADIN", 2, 60)), "table",
        "PALADIN 2 has an endgame row at 60")
    assert_eq(Weights.Row("PALADIN", 2, 59), nil,
        "PALADIN 2 has no leveling row at 59")

    -- New rows in the spec: WARLOCK 1 has a leveling row at 59, none at 60.
    assert_eq(type(Weights.Row("WARLOCK", 1, 59)), "table",
        "WARLOCK 1 has a leveling row at 59")
    assert_eq(Weights.Row("WARLOCK", 1, 60), nil,
        "WARLOCK 1 has no endgame row at 60")

    -- SHAMAN 1 now has a leveling row at 59.
    assert_eq(type(Weights.Row("SHAMAN", 1, 59)), "table",
        "SHAMAN 1 has a leveling row at 59")

    -- PRIEST 1 and 2 have endgame rows at 60, none at 59.
    assert_eq(Weights.Row("PRIEST", 1, 59), nil,
        "PRIEST 1 has no leveling row at 59")
    assert_eq(type(Weights.Row("PRIEST", 1, 60)), "table",
        "PRIEST 1 has an endgame row at 60")
    assert_eq(Weights.Row("PRIEST", 2, 59), nil,
        "PRIEST 2 has no leveling row at 59")
    assert_eq(type(Weights.Row("PRIEST", 2, 60)), "table",
        "PRIEST 2 has an endgame row at 60")

    -- DRUID 3 has an endgame row at 60, none at 59; DRUID 1 and 2 have none.
    assert_eq(Weights.Row("DRUID", 3, 59), nil,
        "DRUID 3 has no leveling row at 59")
    assert_eq(type(Weights.Row("DRUID", 3, 60)), "table",
        "DRUID 3 has an endgame row at 60")
    assert_eq(Weights.Row("DRUID", 1, 60), nil,
        "DRUID 1 has no endgame row at 60")
    assert_eq(Weights.Row("DRUID", 2, 60), nil,
        "DRUID 2 has no endgame row at 60")

    -- ROGUE 1, 2 and 3 now have a leveling row at 59 and a table at 60.
    assert_eq(type(Weights.Row("ROGUE", 1, 59)), "table",
        "ROGUE 1 has a leveling row at 59")
    assert_eq(type(Weights.Row("ROGUE", 1, 60)), "table",
        "ROGUE 1 has an endgame row at 60")
    assert_eq(type(Weights.Row("ROGUE", 1, 70)), "table",
        "ROGUE 1 keeps the endgame row above 60")
    assert_eq(type(Weights.Row("ROGUE", 2, 59)), "table",
        "ROGUE 2 has a leveling row at 59")
    assert_eq(type(Weights.Row("ROGUE", 2, 60)), "table",
        "ROGUE 2 has an endgame row at 60")
    assert_eq(type(Weights.Row("ROGUE", 3, 59)), "table",
        "ROGUE 3 has a leveling row at 59")
    assert_eq(type(Weights.Row("ROGUE", 3, 60)), "table",
        "ROGUE 3 has an endgame row at 60")
end

-- 4: ConsensusBadInputsGiveNoRow
function tests.ConsensusBadInputsGiveNoRow(_, assert_eq)
    local gearNs = F.load()
    local Weights = gearNs.Gear.Weights
    local bad = {
        { "PRIEST", nil, 60 },
        { "PRIEST", 0, 60 },
        { "PRIEST", 4, 60 },
        { "PRIEST", 2.5, 60 },
        { "PRIEST", "3", 60 },
        { "PRIEST", 3, nil },
        { "PRIEST", 3, "60" },
        { "NOPE", 3, 60 },
    }
    for i = 1, #bad do
        local b = bad[i]
        assert_eq(Weights.Row(b[1], b[2], b[3]), nil,
            "Row(" .. tostring(b[1]) .. ", " .. tostring(b[2]) .. ", "
                .. tostring(b[3]) .. ") returns nil")
    end
end

-- 5: ConsensusArcaneValuesIntellectMost
function tests.ConsensusArcaneValuesIntellectMost(_, assert_eq)
    local gearNs = F.load()
    local Weights = gearNs.Gear.Weights
    -- Arcane Intellect fact: Intellect is useful for all three Mage specs
    -- while leveling, but Spell Power matters more.
    local casterRow = Weights.Row("MAGE", 1, 59)
    local fireRow = Weights.Row("MAGE", 2, 59)
    local frostRow = Weights.Row("MAGE", 3, 59)
    assert_eq(casterRow[S.INT] > fireRow[S.INT], true,
        "MAGE spec 1 leveling INT > MAGE spec 2 leveling INT")
    assert_eq(casterRow[S.INT] > frostRow[S.INT], true,
        "MAGE spec 1 leveling INT > MAGE spec 3 leveling INT")
    assert_eq(casterRow[S.INT] < casterRow[S.SP], true,
        "MAGE spec 1 leveling INT < SP")
end

-- 6: ConsensusEveryClassShipsVerified
function tests.ConsensusEveryClassShipsVerified(_, assert_eq)
    local gearNs = F.load()
    local Weights = gearNs.Gear.Weights
    for ci = 1, #ALL_NINE do
        local token = ALL_NINE[ci]
        assert_eq(Weights.IsVerified(token), true,
            token .. " ships verified")
    end
end

-- 7: ConsensusJudgeSilentWhereNoRow
-- Hit and Crit carry no recorded Equip wording yet, so these items use stats the judge can read.
function tests.ConsensusJudgeSilentWhereNoRow(_, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear

    local clothStats = { [S.SP] = 40, [S.INT] = 15 }
    local agiStats = { [S.AGI] = 25, [S.STA] = 5 }

    -- MAGE spec 1 at level 60: the leveling row exists at 59 but not 60.
    withVerifiedDirect(Gear, "MAGE", function()
        local record = F.record("MAGE", 60, {}, { spec = 1, specPoints = 60 })
        local api = F.api({ ["[Cand]"] = { stats = clothStats } })
        assert_eq(Gear.Judge(api, record, chest(1)), nil,
            "MAGE spec 1 level 60 has no row, no verdict")
    end)

    -- WARLOCK spec 1 at level 59 now has a row, at 60 none.
    withVerifiedDirect(Gear, "WARLOCK", function()
        local record = F.record("WARLOCK", 59, {}, { spec = 1, specPoints = 59 })
        local api = F.api({ ["[Cand]"] = { stats = clothStats } })
        assert_eq(type(Gear.Judge(api, record, chest(1))), "table",
            "WARLOCK spec 1 level 59 now has a row, gets a verdict")
    end)

    withVerifiedDirect(Gear, "WARLOCK", function()
        local record = F.record("WARLOCK", 60, {}, { spec = 1, specPoints = 60 })
        local api = F.api({ ["[Cand]"] = { stats = clothStats } })
        assert_eq(Gear.Judge(api, record, chest(1)), nil,
            "WARLOCK spec 1 level 60 has no row, no verdict")
    end)

    -- PRIEST spec 3 at 59 now has a leveling row, gets a verdict.
    withVerifiedDirect(Gear, "PRIEST", function()
        local record = F.record("PRIEST", 59, {}, { spec = 3, specPoints = 59 })
        local api = F.api({ ["[Cand]"] = { stats = clothStats } })
        assert_eq(type(Gear.Judge(api, record, chest(1))), "table",
            "PRIEST spec 3 level 59 now has a row, gets a verdict")
    end)

    -- HUNTER spec 1 at 60: the Beast Mastery row only exists while leveling.
    withVerifiedDirect(Gear, "HUNTER", function()
        local record = F.record("HUNTER", 60, {}, { spec = 1, specPoints = 60 })
        local api = F.api({ ["[Cand]"] = { stats = agiStats } })
        assert_eq(Gear.Judge(api, record, chest(2)), nil,
            "HUNTER spec 1 level 60 has no row, no verdict")
    end)

    -- PRIEST spec 1 at 59: endgame row exists at 60, none at 59.
    withVerifiedDirect(Gear, "PRIEST", function()
        local record = F.record("PRIEST", 59, {}, { spec = 1, specPoints = 59 })
        local api = F.api({ ["[Cand]"] = { stats = clothStats } })
        assert_eq(Gear.Judge(api, record, chest(1)), nil,
            "PRIEST spec 1 level 59 has no row, no verdict")
    end)

    -- PRIEST spec 2 at 59: endgame row exists at 60, none at 59.
    withVerifiedDirect(Gear, "PRIEST", function()
        local record = F.record("PRIEST", 59, {}, { spec = 2, specPoints = 59 })
        local api = F.api({ ["[Cand]"] = { stats = clothStats } })
        assert_eq(Gear.Judge(api, record, chest(1)), nil,
            "PRIEST spec 2 level 59 has no row, no verdict")
    end)

    -- SHAMAN spec 1 at 59 now has a leveling row.
    withVerifiedDirect(Gear, "SHAMAN", function()
        local record = F.record("SHAMAN", 59, {}, { spec = 1, specPoints = 59 })
        local api = F.api({ ["[Cand]"] = { stats = clothStats } })
        assert_eq(type(Gear.Judge(api, record, chest(2))), "table",
            "SHAMAN spec 1 level 59 now has a row, gets a verdict")
    end)

    -- DRUID spec 1 level 60 has no row, no verdict.
    withVerifiedDirect(Gear, "DRUID", function()
        local record = F.record("DRUID", 60, {}, { spec = 1, specPoints = 60 })
        local api = F.api({ ["[Cand]"] = { stats = clothStats } })
        assert_eq(Gear.Judge(api, record, chest(2)), nil,
            "DRUID spec 1 level 60 has no row, no verdict")
    end)

    -- DRUID spec 2 level 60 has no row, no verdict.
    withVerifiedDirect(Gear, "DRUID", function()
        local record = F.record("DRUID", 60, {}, { spec = 2, specPoints = 60 })
        local api = F.api({ ["[Cand]"] = { stats = clothStats } })
        assert_eq(Gear.Judge(api, record, chest(2)), nil,
            "DRUID spec 2 level 60 has no row, no verdict")
    end)

    -- DRUID spec 3 level 59 has no row, no verdict.
    withVerifiedDirect(Gear, "DRUID", function()
        local record = F.record("DRUID", 59, {}, { spec = 3, specPoints = 59 })
        local api = F.api({ ["[Cand]"] = { stats = clothStats } })
        assert_eq(Gear.Judge(api, record, chest(2)), nil,
            "DRUID spec 3 level 59 has no row, no verdict")
    end)

    -- ROGUE spec 1 level 59 now has a leveling row, gets a verdict.
    withVerifiedDirect(Gear, "ROGUE", function()
        local record = F.record("ROGUE", 59, {}, { spec = 1, specPoints = 59 })
        local api = F.api({ ["[Cand]"] = { stats = agiStats } })
        assert_eq(type(Gear.Judge(api, record, chest(2))), "table",
            "ROGUE spec 1 level 59 now has a row, gets a verdict")
    end)
end

-- 8: ConsensusJudgeSpeaksWhereRowExists
function tests.ConsensusJudgeSpeaksWhereRowExists(_, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear

    -- PRIEST spec 3 level 60, cloth chest with Spell Power and Intellect, empty slot.
    withVerifiedDirect(Gear, "PRIEST", function()
        local record = F.record("PRIEST", 60, {}, { spec = 3, specPoints = 60 })
        local api = F.api({ ["[Cand]"] = { stats = { [S.SP] = 40, [S.INT] = 10 } } })
        local v = Gear.Judge(api, record, chest(1))
        assert_eq(type(v), "table",
            "PRIEST spec 3 level 60 gets a verdict")
        assert_eq(v.verdict, "upgrade",
            "PRIEST spec 3 level 60 sees an upgrade")
    end)

    -- SHAMAN spec 3 level 60, leather chest with SPH and Int, empty slot.
    withVerifiedDirect(Gear, "SHAMAN", function()
        local record = F.record("SHAMAN", 60, {}, { spec = 3, specPoints = 60 })
        local api = F.api({ ["[Cand]"] = { stats = { [S.SPH] = 40, [S.INT] = 15 } } })
        local v = Gear.Judge(api, record, chest(2))
        assert_eq(type(v), "table",
            "SHAMAN spec 3 level 60 gets a verdict")
        assert_eq(v.verdict, "upgrade",
            "SHAMAN spec 3 level 60 sees an upgrade")
    end)

    -- DRUID spec 3 level 60, leather chest with Healing Power and Int, empty slot.
    withVerifiedDirect(Gear, "DRUID", function()
        local record = F.record("DRUID", 60, {}, { spec = 3, specPoints = 60 })
        local api = F.api({ ["[Cand]"] = { stats = { [S.SPH] = 40, [S.INT] = 15 } } })
        local v = Gear.Judge(api, record, chest(2))
        assert_eq(type(v), "table",
            "DRUID spec 3 level 60 gets a verdict")
        assert_eq(v.verdict, "upgrade",
            "DRUID spec 3 level 60 sees an upgrade")
    end)

    -- ROGUE spec 1 level 60, leather chest with Agility, empty slot.
    withVerifiedDirect(Gear, "ROGUE", function()
        local record = F.record("ROGUE", 60, {}, { spec = 1, specPoints = 60 })
        local api = F.api({ ["[Cand]"] = { stats = { [S.AGI] = 25, [S.STA] = 5 } } })
        local v = Gear.Judge(api, record, chest(2))
        assert_eq(type(v), "table",
            "ROGUE spec 1 level 60 gets a verdict")
        assert_eq(v.verdict, "upgrade",
            "ROGUE spec 1 level 60 sees an upgrade")
    end)

    -- DRUID spec 2 level 60, leather chest with stats, should have no row, no verdict.
    withVerifiedDirect(Gear, "DRUID", function()
        local record = F.record("DRUID", 60, {}, { spec = 2, specPoints = 60 })
        local api = F.api({ ["[Cand]"] = { stats = { [S.AGI] = 25, [S.STA] = 5 } } })
        assert_eq(Gear.Judge(api, record, chest(2)), nil,
            "DRUID spec 2 level 60 has no row, no verdict")
    end)

    -- HUNTER spec 1 level 59, leather chest with Agility and Stamina, empty slot.
    withVerifiedDirect(Gear, "HUNTER", function()
        local record = F.record("HUNTER", 59, {}, { spec = 1, specPoints = 59 })
        local api = F.api({ ["[Cand]"] = { stats = { [S.AGI] = 25, [S.STA] = 5 } } })
        local v = Gear.Judge(api, record, chest(2))
        assert_eq(type(v), "table",
            "HUNTER spec 1 level 59 gets a verdict")
        assert_eq(v.verdict, "upgrade",
            "HUNTER spec 1 level 59 sees an upgrade")
    end)

    -- MAGE spec 2 level 59 (Fire), cloth chest with SP and INT, empty slot.
    withVerifiedDirect(Gear, "MAGE", function()
        local record = F.record("MAGE", 59, {}, { spec = 2, specPoints = 59 })
        local api = F.api({ ["[Cand]"] = { stats = { [S.SP] = 40, [S.INT] = 10 } } })
        local v = Gear.Judge(api, record, chest(1))
        assert_eq(type(v), "table",
            "MAGE spec 2 level 59 gets a verdict")
        assert_eq(v.verdict, "upgrade",
            "MAGE spec 2 level 59 sees an upgrade")
    end)

    -- MAGE spec 1 level 59 (Arcane), worn cloth chest with SP and INT,
    -- candidate cloth chest with higher SP and INT.
    withVerifiedDirect(Gear, "MAGE", function()
        local wornSlots = { [5] = F.slot(9001, "[Worn]", "INVTYPE_CHEST") }
        local record = F.record("MAGE", 59, wornSlots, { spec = 1, specPoints = 59 })
        local api = F.api({
            ["[Cand]"] = { stats = { [S.SP] = 40, [S.INT] = 10 } },
            ["[Worn]"] = { stats = { [S.SP] = 20, [S.INT] = 5 } },
        })
        local v = Gear.Judge(api, record, chest(1))
        assert_eq(type(v), "table",
            "MAGE spec 1 level 59 worn comparison gets a verdict")
        assert_eq(v.verdict, "upgrade",
            "MAGE spec 1 level 59 worn comparison sees an upgrade")
    end)

    -- The Shadow row must not call a pure healing item an upgrade over a
    -- worn item with Spell Power and Intellect.
    withVerifiedDirect(Gear, "PRIEST", function()
        local wornSlots = { [5] = F.slot(9001, "[Worn]", "INVTYPE_CHEST") }
        local record = F.record("PRIEST", 60, wornSlots, { spec = 3, specPoints = 60 })
        local api = F.api({
            ["[Cand]"] = { stats = { [S.SPH] = 40 } },
            ["[Worn]"] = { stats = { [S.SP] = 30, [S.INT] = 5 } },
        })
        local v = Gear.Judge(api, record, chest(1))
        assert_eq(v == nil or v.verdict ~= "upgrade", true,
            "a SPH-only chest is not an upgrade for Shadow")
    end)
end

-- 9: ConsensusItemWithAnUnkeyedStatIsLow
-- Expertise, Haste and Spell Pierce have no stat key in Weights, so the
-- judge now gives a low confidence verdict for an item carrying one, and
-- still speaks for the same item without it (positive control).
function tests.ConsensusItemWithAnUnkeyedStatIsLow(_, assert_eq)
    local gearNs = F.load()
    local Gear = gearNs.Gear

    -- PALADIN spec 3 level 60 (Retribution) has an endgame row.
    -- A plate chest (subclass 4) with STR and STA is usable by a Paladin at 60,
    -- and the row should produce an "upgrade" verdict.
    withVerifiedDirect(Gear, "PALADIN", function()
        local record = F.record("PALADIN", 60, {}, { spec = 3, specPoints = 60 })

        -- Control: STR + STA only, both have format strings in the fixture so
        -- the tooltip lines match.  Empty slot => upgrade.
        local controlStats = { [S.STR] = 20, [S.STA] = 10 }
        local controlApi = F.api({ ["[Cand]"] = { stats = controlStats } })
        local v = Gear.Judge(controlApi, record, chest(4))
        assert_eq(type(v), "table",
            "PALADIN spec 3 level 60 control item returns a verdict")
        assert_eq(v.verdict, "upgrade",
            "PALADIN spec 3 level 60 control item is an upgrade")

        -- Same item with an extra stat key that has no weight key: Expertise.
        -- Now it returns a low confidence verdict.
        local unkeyedStats = { [S.STR] = 20, [S.STA] = 10,
            ["ITEM_MOD_EXPERTISE_RATING_SHORT"] = 8 }
        local unkeyedApi = F.api({ ["[Cand]"] = { stats = unkeyedStats } })
        local v2 = Gear.Judge(unkeyedApi, record, chest(4))
        assert_eq(type(v2), "table",
            "PALADIN spec 3 level 60 item with Expertise returns a verdict")
        assert_eq(v2.verdict, "upgrade",
            "PALADIN spec 3 level 60 item with Expertise is upgrade")
        assert_eq(v2.confidence, "low",
            "PALADIN spec 3 level 60 item with Expertise is low")
        local found, _ = string.find(v2.reason, "Ignores Expertise")
        assert_eq(found ~= nil, true,
            "PALADIN spec 3 level 60 item with Expertise reason mentions Expertise")
    end)
end

-- ConsensusEveryRowRestsOnThreePublishers
-- Every pinned row must record at least three distinct publishers, unless it
-- names an owner exception in place of that agreement, and the combined
-- "Icy Veins/wow.gg" entry must never be split into two names.
function tests.ConsensusEveryRowRestsOnThreePublishers(_, assert_eq)
    for key, pinned in pairs(PINNED) do
        local publishers = pinned.publishers
        assert_eq(type(publishers), "table",
            key .. " records a publishers list")
        local exception = type(pinned.exception) == "string" and pinned.exception ~= ""
        -- The owner ruled exceptions, for the three Rogue rows at 60,
        -- the Rogue leveling rows and the five new leveling rows; any
        -- other row, or any other reason text, fails here.
        if exception then
            assert_eq(OWNER_EXCEPTION_ROWS[key] ~= nil, true,
                key .. " names an owner exception, which only the listed rows may")
            assert_eq(pinned.exception, OWNER_EXCEPTION_ROWS[key],
                key .. " names its approved owner exception")
        end
        assert_eq(#publishers >= 3 or exception, true,
            key .. " rests on at least three publishers or an owner exception (has "
                .. #publishers .. ")")
        local seen = {}
        local hasIcyVeins, hasWowGg = false, false
        for i = 1, #publishers do
            local name = publishers[i]
            assert_eq(seen[name] == nil, true,
                key .. " lists " .. tostring(name) .. " more than once")
            seen[name] = true
            if name == "Icy Veins" then
                hasIcyVeins = true
            end
            if name == "wow.gg" then
                hasWowGg = true
            end
        end
        assert_eq(hasIcyVeins and hasWowGg, false,
            key .. " splits \"Icy Veins/wow.gg\" into two separate names")
    end
end

-- 10: ConsensusAgreementDepthMatchesPinned
-- Every pinned row's Weights.Agreement(row).depth matches the pinned
-- depth and equals the number of stats in top.  Every pinned row with
-- depth 1 has exactly one tier.
function tests.ConsensusAgreementDepthMatchesPinned(_, assert_eq)
    local gearNs = F.load()
    local Weights = gearNs.Gear.Weights
    for key, pinned in pairs(PINNED) do
        local class, tree, band = parseKey(key)
        local row = Weights.Row(class, tonumber(tree), BAND_LEVEL[band])
        assert_eq(type(row), "table", key .. " has a row")

        local ag = Weights.Agreement(row)
        assert_eq(type(ag), "table", key .. " has agreement data")

        assert_eq(ag.depth, pinned.depth,
            key .. " agreement depth " .. ag.depth .. " matches pinned " .. pinned.depth)

        -- Count stats in top (strings count 1, tables count their elements).
        local topCount = 0
        for i = 1, #pinned.top do
            local entry = pinned.top[i]
            if type(entry) == "table" then
                topCount = topCount + #entry
            else
                topCount = topCount + 1
            end
        end
        assert_eq(ag.depth, topCount,
            key .. " depth equals number of stats in top")

        -- Verify top lists match: same number of entries, each entry equal
        -- (string compares equal, table compares member by member in order).
        assert_eq(#ag.top, #pinned.top,
            key .. " agreement top length " .. #ag.top .. " matches pinned top length " .. #pinned.top)
        for i = 1, #pinned.top do
            local agEntry = ag.top[i]
            local pinEntry = pinned.top[i]
            if type(agEntry) == "string" then
                assert_eq(agEntry, pinEntry,
                    key .. " agreement top[" .. i .. "] string " .. tostring(agEntry) .. " matches pinned " .. tostring(pinEntry))
            else
                -- Both tables; compare member by member.
                assert_eq(type(agEntry), "table",
                    key .. " agreement top[" .. i .. "] is a table")
                assert_eq(type(pinEntry), "table",
                    key .. " pinned top[" .. i .. "] is a table")
                assert_eq(#agEntry, #pinEntry,
                    key .. " agreement top[" .. i .. "] length " .. #agEntry .. " matches pinned " .. #pinEntry)
                for j = 1, #pinEntry do
                    assert_eq(agEntry[j], pinEntry[j],
                        key .. " agreement top[" .. i .. "][" .. j .. "] " .. tostring(agEntry[j]) .. " matches pinned " .. tostring(pinEntry[j]))
                end
            end
        end

        -- Depth 1 rows have exactly one tier.
        if pinned.depth == 1 then
            assert_eq(#pinned.tiers, 1,
                key .. " depth 1 row has exactly one tier, got " .. #pinned.tiers)
        end
    end
end

return tests
