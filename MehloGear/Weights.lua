local _, ns = ...

local Gear = ns.Gear
local Weights = {}
Gear.Weights = Weights

-- Weights are our own numbers from stat priorities per role, non-negative,
-- in "attack power equivalent" units.  A class ships with verified = false
-- until its tree order and weights pass the in-game checks, and an
-- unverified class gets no verdict at all.

Weights.ARMOR_KEY = "RESISTANCE0_NAME"
Weights.DPS_KEY = "ITEM_MOD_DAMAGE_PER_SECOND_SHORT"
Weights.RANGED_DPS_KEY = "RANGED_DPS"

Weights.MARGIN = { armor = 0.05, weapon = 0.10 }
Weights.STALE_LEVEL_OFFSET = 9

Weights.NO_LINE_KEYS = {
    [Weights.ARMOR_KEY] = true,
    [Weights.DPS_KEY] = true,
    ["RESISTANCE1_NAME"] = true,
    ["RESISTANCE2_NAME"] = true,
    ["RESISTANCE3_NAME"] = true,
    ["RESISTANCE4_NAME"] = true,
    ["RESISTANCE5_NAME"] = true,
    ["RESISTANCE6_NAME"] = true,
}

Weights.NEUTRAL_KEYS = {
    ["ITEM_MOD_HEALTH_SHORT"] = true,
    ["ITEM_MOD_MANA_SHORT"] = true,
    ["ITEM_MOD_HEALTH_REGENERATION_SHORT"] = true,
    ["RESISTANCE1_NAME"] = true,
    ["RESISTANCE2_NAME"] = true,
    ["RESISTANCE3_NAME"] = true,
    ["RESISTANCE4_NAME"] = true,
    ["RESISTANCE5_NAME"] = true,
    ["RESISTANCE6_NAME"] = true,
}

-- Copies a weight template into a fresh table for a tree row or default
-- row.  The table returned owns all keys and values.
local function copy(row)
    local r = {}
    for key, value in pairs(row) do
        r[key] = value
    end
    return r
end

-- Weight templates (archetypes).
local STR_MELEE = {
    ["ITEM_MOD_STRENGTH_SHORT"] = 2.0,
    ["ITEM_MOD_AGILITY_SHORT"] = 1.0,
    ["ITEM_MOD_STAMINA_SHORT"] = 0.3,
    ["ITEM_MOD_ATTACK_POWER_SHORT"] = 1.0,
    ["ITEM_MOD_CRIT_RATING_SHORT"] = 1.5,
    ["ITEM_MOD_HIT_RATING_SHORT"] = 2.0,
    ["ITEM_MOD_DODGE_RATING_SHORT"] = 0.2,
    ["ITEM_MOD_PARRY_RATING_SHORT"] = 0.2,
    ["RESISTANCE0_NAME"] = 0.03,
    ["ITEM_MOD_DAMAGE_PER_SECOND_SHORT"] = 14,
    ["RANGED_DPS"] = 3,
}

local AGI_MELEE = {
    ["ITEM_MOD_AGILITY_SHORT"] = 1.4,
    ["ITEM_MOD_STRENGTH_SHORT"] = 1.0,
    ["ITEM_MOD_STAMINA_SHORT"] = 0.2,
    ["ITEM_MOD_ATTACK_POWER_SHORT"] = 1.0,
    ["ITEM_MOD_CRIT_RATING_SHORT"] = 1.5,
    ["ITEM_MOD_HIT_RATING_SHORT"] = 2.0,
    ["ITEM_MOD_DODGE_RATING_SHORT"] = 0.2,
    ["RESISTANCE0_NAME"] = 0.02,
    ["ITEM_MOD_DAMAGE_PER_SECOND_SHORT"] = 12,
    ["RANGED_DPS"] = 3,
}

local FERAL = {
    ["ITEM_MOD_STRENGTH_SHORT"] = 1.2,
    ["ITEM_MOD_AGILITY_SHORT"] = 1.2,
    ["ITEM_MOD_STAMINA_SHORT"] = 0.6,
    ["ITEM_MOD_FERAL_ATTACK_POWER_SHORT"] = 1.0,
    ["ITEM_MOD_ATTACK_POWER_SHORT"] = 0.3,
    ["ITEM_MOD_CRIT_RATING_SHORT"] = 1.0,
    ["ITEM_MOD_HIT_RATING_SHORT"] = 1.5,
    ["ITEM_MOD_DODGE_RATING_SHORT"] = 0.4,
    ["RESISTANCE0_NAME"] = 0.04,
    ["ITEM_MOD_DAMAGE_PER_SECOND_SHORT"] = 0,
    ["RANGED_DPS"] = 0,
}

local TANK = {
    ["ITEM_MOD_STAMINA_SHORT"] = 2.0,
    ["ITEM_MOD_STRENGTH_SHORT"] = 0.8,
    ["ITEM_MOD_AGILITY_SHORT"] = 1.0,
    ["ITEM_MOD_ATTACK_POWER_SHORT"] = 0.3,
    ["RESISTANCE0_NAME"] = 0.1,
    ["ITEM_MOD_DEFENSE_SKILL_RATING_SHORT"] = 2.0,
    ["ITEM_MOD_DODGE_RATING_SHORT"] = 1.8,
    ["ITEM_MOD_PARRY_RATING_SHORT"] = 1.5,
    ["ITEM_MOD_BLOCK_RATING_SHORT"] = 1.2,
    ["ITEM_MOD_BLOCK_VALUE_SHORT"] = 0.5,
    ["ITEM_MOD_HIT_RATING_SHORT"] = 1.0,
    ["ITEM_MOD_CRIT_RATING_SHORT"] = 0.5,
    ["ITEM_MOD_DAMAGE_PER_SECOND_SHORT"] = 4,
    ["RANGED_DPS"] = 1,
}

local HUNTER_RANGED = {
    ["ITEM_MOD_AGILITY_SHORT"] = 2.2,
    ["ITEM_MOD_RANGED_ATTACK_POWER_SHORT"] = 1.0,
    ["ITEM_MOD_ATTACK_POWER_SHORT"] = 0.4,
    ["ITEM_MOD_STRENGTH_SHORT"] = 0.4,
    ["ITEM_MOD_STAMINA_SHORT"] = 0.4,
    ["ITEM_MOD_INTELLECT_SHORT"] = 0.5,
    ["ITEM_MOD_CRIT_RATING_SHORT"] = 1.5,
    ["ITEM_MOD_HIT_RATING_SHORT"] = 2.0,
    ["RESISTANCE0_NAME"] = 0.02,
    ["ITEM_MOD_DAMAGE_PER_SECOND_SHORT"] = 1.5,
    ["RANGED_DPS"] = 20,
}

local CASTER = {
    ["ITEM_MOD_INTELLECT_SHORT"] = 1.0,
    ["ITEM_MOD_SPELL_POWER_SHORT"] = 2.0,
    ["ITEM_MOD_SPELL_DAMAGE_DONE_SHORT"] = 2.0,
    ["ITEM_MOD_STAMINA_SHORT"] = 0.5,
    ["ITEM_MOD_SPIRIT_SHORT"] = 0.3,
    ["ITEM_MOD_CRIT_RATING_SHORT"] = 1.5,
    ["ITEM_MOD_HIT_RATING_SHORT"] = 2.0,
    ["ITEM_MOD_MANA_REGENERATION_SHORT"] = 0.8,
    ["RESISTANCE0_NAME"] = 0.005,
    ["ITEM_MOD_DAMAGE_PER_SECOND_SHORT"] = 0,
    ["RANGED_DPS"] = 1.0,
}

local HEALER = {
    ["ITEM_MOD_SPELL_HEALING_DONE_SHORT"] = 2.0,
    ["ITEM_MOD_SPELL_POWER_SHORT"] = 1.0,
    ["ITEM_MOD_INTELLECT_SHORT"] = 1.2,
    ["ITEM_MOD_SPIRIT_SHORT"] = 0.8,
    ["ITEM_MOD_MANA_REGENERATION_SHORT"] = 2.0,
    ["ITEM_MOD_STAMINA_SHORT"] = 0.3,
    ["ITEM_MOD_CRIT_RATING_SHORT"] = 1.0,
    ["RESISTANCE0_NAME"] = 0.005,
    ["ITEM_MOD_DAMAGE_PER_SECOND_SHORT"] = 0,
    ["RANGED_DPS"] = 0.5,
}

-- Every key that appears in any template, used for class default rows.
local ALL_DEFAULT_KEYS = {
    ["ITEM_MOD_STRENGTH_SHORT"] = true,
    ["ITEM_MOD_AGILITY_SHORT"] = true,
    ["ITEM_MOD_STAMINA_SHORT"] = true,
    ["ITEM_MOD_INTELLECT_SHORT"] = true,
    ["ITEM_MOD_SPIRIT_SHORT"] = true,
    ["ITEM_MOD_ATTACK_POWER_SHORT"] = true,
    ["ITEM_MOD_RANGED_ATTACK_POWER_SHORT"] = true,
    ["ITEM_MOD_FERAL_ATTACK_POWER_SHORT"] = true,
    ["ITEM_MOD_SPELL_POWER_SHORT"] = true,
    ["ITEM_MOD_SPELL_DAMAGE_DONE_SHORT"] = true,
    ["ITEM_MOD_SPELL_HEALING_DONE_SHORT"] = true,
    ["ITEM_MOD_CRIT_RATING_SHORT"] = true,
    ["ITEM_MOD_HIT_RATING_SHORT"] = true,
    ["ITEM_MOD_DEFENSE_SKILL_RATING_SHORT"] = true,
    ["ITEM_MOD_DODGE_RATING_SHORT"] = true,
    ["ITEM_MOD_PARRY_RATING_SHORT"] = true,
    ["ITEM_MOD_BLOCK_RATING_SHORT"] = true,
    ["ITEM_MOD_BLOCK_VALUE_SHORT"] = true,
    ["ITEM_MOD_MANA_REGENERATION_SHORT"] = true,
    ["RESISTANCE0_NAME"] = true,
    ["ITEM_MOD_DAMAGE_PER_SECOND_SHORT"] = true,
    ["RANGED_DPS"] = true,
}

-- Builds a default row: every key from ALL_DEFAULT_KEYS set to 0, then
-- overwritten by the template copy.
local function defaultRow(template)
    local r = {}
    for key in pairs(ALL_DEFAULT_KEYS) do
        r[key] = 0
    end
    for key, value in pairs(template) do
        r[key] = value
    end
    return r
end

-- Tree order per class is read from the game and checked in game before
-- verified is set to true, and the armor and weapon tables are checked
-- against the client rules in the same step.
Weights.CLASSES = {
    WARRIOR = {
        verified = false,
        dualWield = true,
        [1] = copy(STR_MELEE),
        [2] = copy(STR_MELEE),
        [3] = copy(TANK),
        default = defaultRow(STR_MELEE),
    },
    PALADIN = {
        verified = false,
        dualWield = false,
        [1] = copy(HEALER),
        [2] = copy(TANK),
        [3] = copy(STR_MELEE),
        default = defaultRow(STR_MELEE),
    },
    HUNTER = {
        verified = false,
        dualWield = true,
        [1] = copy(HUNTER_RANGED),
        [2] = copy(HUNTER_RANGED),
        [3] = copy(HUNTER_RANGED),
        default = defaultRow(HUNTER_RANGED),
    },
    ROGUE = {
        verified = false,
        dualWield = true,
        [1] = copy(AGI_MELEE),
        [2] = copy(AGI_MELEE),
        [3] = copy(AGI_MELEE),
        default = defaultRow(AGI_MELEE),
    },
    PRIEST = {
        verified = false,
        dualWield = false,
        [1] = copy(HEALER),
        [2] = copy(HEALER),
        [3] = copy(CASTER),
        default = defaultRow(HEALER),
    },
    -- Shamans cannot dual wield on Forever.
    SHAMAN = {
        verified = false,
        dualWield = false,
        [1] = copy(CASTER),
        [2] = copy(STR_MELEE),
        [3] = copy(HEALER),
        default = defaultRow(STR_MELEE),
    },
    MAGE = {
        verified = false,
        dualWield = false,
        [1] = copy(CASTER),
        [2] = copy(CASTER),
        [3] = copy(CASTER),
        default = defaultRow(CASTER),
    },
    WARLOCK = {
        verified = false,
        dualWield = false,
        [1] = copy(CASTER),
        [2] = copy(CASTER),
        [3] = copy(CASTER),
        default = defaultRow(CASTER),
    },
    DRUID = {
        verified = false,
        dualWield = false,
        [1] = copy(CASTER),
        [2] = copy(FERAL),
        [3] = copy(HEALER),
        default = defaultRow(FERAL),
    },
}

Weights.ARMOR_BY_CLASS = {
    WARRIOR = {
        steps = {
            { level = 1, subclasses = { [1] = true, [2] = true, [3] = true } },
            { level = 40, subclasses = { [1] = true, [2] = true, [3] = true, [4] = true } },
        },
        shield = true,
    },
    PALADIN = {
        steps = {
            { level = 1, subclasses = { [1] = true, [2] = true, [3] = true } },
            { level = 40, subclasses = { [1] = true, [2] = true, [3] = true, [4] = true } },
        },
        shield = true,
    },
    HUNTER = {
        steps = {
            { level = 1, subclasses = { [1] = true, [2] = true } },
            { level = 40, subclasses = { [1] = true, [2] = true, [3] = true } },
        },
        shield = false,
    },
    ROGUE = {
        steps = {
            { level = 1, subclasses = { [1] = true, [2] = true } },
        },
        shield = false,
    },
    PRIEST = {
        steps = {
            { level = 1, subclasses = { [1] = true } },
        },
        shield = false,
    },
    SHAMAN = {
        steps = {
            { level = 1, subclasses = { [1] = true, [2] = true } },
            { level = 40, subclasses = { [1] = true, [2] = true, [3] = true } },
        },
        shield = true,
    },
    MAGE = {
        steps = {
            { level = 1, subclasses = { [1] = true } },
        },
        shield = false,
    },
    WARLOCK = {
        steps = {
            { level = 1, subclasses = { [1] = true } },
        },
        shield = false,
    },
    DRUID = {
        steps = {
            { level = 1, subclasses = { [1] = true, [2] = true } },
        },
        shield = false,
    },
}

Weights.WEAPONS_BY_CLASS = {
    WARRIOR = {
        [0] = true, [1] = true, [2] = true, [3] = true, [4] = true,
        [5] = true, [6] = true, [7] = true, [8] = true, [10] = true,
        [13] = true, [15] = true, [16] = true, [18] = true,
    },
    PALADIN = {
        [0] = true, [1] = true, [4] = true, [5] = true, [6] = true,
        [7] = true, [8] = true,
    },
    HUNTER = {
        [0] = true, [1] = true, [2] = true, [3] = true, [6] = true,
        [7] = true, [8] = true, [10] = true, [13] = true, [15] = true,
        [16] = true, [18] = true,
    },
    ROGUE = {
        [0] = true, [2] = true, [3] = true, [4] = true, [7] = true,
        [13] = true, [15] = true, [16] = true, [18] = true,
    },
    PRIEST = {
        [4] = true, [10] = true, [15] = true, [19] = true,
    },
    SHAMAN = {
        [0] = true, [1] = true, [4] = true, [5] = true, [10] = true,
        [13] = true, [15] = true,
    },
    MAGE = {
        [7] = true, [10] = true, [15] = true, [19] = true,
    },
    WARLOCK = {
        [7] = true, [10] = true, [15] = true, [19] = true,
    },
    -- Polearms are new for Druids on Forever.
    DRUID = {
        [4] = true, [5] = true, [6] = true, [10] = true, [13] = true,
        [15] = true,
    },
}

-- These wordings are recorded from the client in game (entries read from
-- the client: "+%d Attack Power." and "Increases damage and healing done
-- by magical spells and effects by up to %d.") and anything not listed
-- means no verdict.
Weights.EQUIP_FORMATS = {
    { format = "+%d Attack Power.", key = "ITEM_MOD_ATTACK_POWER_SHORT" },
    { format = "Increases ranged attack power by %d.", key = "ITEM_MOD_RANGED_ATTACK_POWER_SHORT" },
    { format = "+%d Attack Power when fighting Cats, Bears, Dire Bears, and Moonkin forms only.", key = "ITEM_MOD_FERAL_ATTACK_POWER_SHORT" },
    { format = "Increases damage and healing done by magical spells and effects by up to %d.", key = "ITEM_MOD_SPELL_POWER_SHORT" },
    { format = "Increases healing done by spells and effects by up to %d.", key = "ITEM_MOD_SPELL_HEALING_DONE_SHORT" },
    { format = "Increases damage done by magical spells and effects by up to %d.", key = "ITEM_MOD_SPELL_DAMAGE_DONE_SHORT" },
    { format = "Restores %d mana per 5 sec.", key = "ITEM_MOD_MANA_REGENERATION_SHORT" },
    { format = "Increases your defense skill by %d.", key = "ITEM_MOD_DEFENSE_SKILL_RATING_SHORT" },
    { format = "Increases your chance to dodge an attack by %d.", key = "ITEM_MOD_DODGE_RATING_SHORT" },
    { format = "Increases your chance to parry an attack by %d.", key = "ITEM_MOD_PARRY_RATING_SHORT" },
    { format = "Increases the block value of your shield by %d.", key = "ITEM_MOD_BLOCK_VALUE_SHORT" },
}

function Weights.IsVerified(class)
    local entry = Weights.CLASSES[class]
    if type(entry) ~= "table" then
        return false
    end
    return entry.verified == true
end

function Weights.Row(class, spec)
    local entry = Weights.CLASSES[class]
    if type(entry) ~= "table" then
        return nil
    end
    if type(spec) == "number" and spec >= 1 and spec <= 3 then
        local row = entry[spec]
        if row ~= nil then
            return row
        end
    end
    return entry.default
end

function Weights.IsKnown(class, key)
    local entry = Weights.CLASSES[class]
    if type(entry) ~= "table" then
        return false
    end
    local row = entry.default
    if row ~= nil and row[key] ~= nil then
        return true
    end
    if Weights.NEUTRAL_KEYS[key] then
        return true
    end
    return false
end

function Weights.Score(row, stats, ranged)
    if type(row) ~= "table" then
        return 0
    end
    if type(stats) ~= "table" then
        return 0
    end
    local total = 0
    for key, value in pairs(stats) do
        if type(value) == "number" then
            local weight
            if key == Weights.DPS_KEY then
                if ranged then
                    weight = row[Weights.RANGED_DPS_KEY]
                else
                    weight = row[Weights.DPS_KEY]
                end
            else
                weight = row[key]
            end
            if type(weight) == "number" then
                total = total + weight * value
            end
        end
    end
    return total
end

function Weights.ArmorUsable(class, level, classID, subclassID, equipLoc)
    local entry = Weights.ARMOR_BY_CLASS[class]
    if type(entry) ~= "table" then
        return nil
    end
    if classID ~= 4 then
        return nil
    end
    if type(subclassID) ~= "number" then
        return nil
    end
    -- Exempt slots: these never get an armor verdict.
    if equipLoc == "INVTYPE_CLOAK" or equipLoc == "INVTYPE_NECK"
        or equipLoc == "INVTYPE_FINGER" or equipLoc == "INVTYPE_TRINKET" then
        return true
    end
    -- Relics and subclass 0 are not an armor wear check.
    if subclassID == 0 then
        return true
    end
    if subclassID == 6 then
        -- Shield: governed by the shield flag.
        return entry.shield
    end
    if subclassID >= 1 and subclassID <= 4 then
        if type(level) ~= "number" then
            return nil
        end
        -- Walk steps in reverse to find the step matching the level.
        local steps = entry.steps
        local found = nil
        for i = #steps, 1, -1 do
            local step = steps[i]
            if level >= step.level then
                found = step
                break
            end
        end
        if found == nil then
            return false
        end
        return found.subclasses[subclassID] == true
    end
    -- Any other subclassID (relics etc.) returns nil.
    return nil
end

function Weights.WeaponUsable(class, classID, subclassID)
    if classID ~= 2 then
        return nil
    end
    local entry = Weights.WEAPONS_BY_CLASS[class]
    if type(entry) ~= "table" then
        return nil
    end
    return entry[subclassID] == true
end