local _, ns = ...

local Disenchant = {}
ns.Disenchant = Disenchant

-- Approximate classic-style disenchant odds, written down by hand from
-- the classic game mechanics so advice works before Forever publishes
-- its own numbers. If Forever's real odds differ, correct the bands
-- below; nothing else reads them. Chances in a band always sum to 1.
--
-- Reagent item ids:
--   dusts: Strange 10940, Soul 11083, Vision 11137, Dream 11176,
--          Illusion 16204
--   essences: Lesser/Greater Magic 10938/10939, Astral 10998/11082,
--             Mystic 11134/11135, Nether 11174/11175,
--             Eternal 16202/16203
--   shards: Small/Large Glimmering 10978/11084, Glowing 11138/11139,
--           Radiant 11177/11178, Brilliant 14343/14344,
--           Nexus Crystal 20725

local STRANGE_DUST, SOUL_DUST, VISION_DUST, DREAM_DUST, ILLUSION_DUST =
    10940, 11083, 11137, 11176, 16204
local LESSER_MAGIC, GREATER_MAGIC = 10938, 10939
local LESSER_ASTRAL, GREATER_ASTRAL = 10998, 11082
local LESSER_MYSTIC, GREATER_MYSTIC = 11134, 11135
local LESSER_NETHER, GREATER_NETHER = 11174, 11175
local LESSER_ETERNAL, GREATER_ETERNAL = 16202, 16203
local SMALL_GLIMMERING, LARGE_GLIMMERING = 10978, 11084
local SMALL_GLOWING, LARGE_GLOWING = 11138, 11139
local SMALL_RADIANT, LARGE_RADIANT = 11177, 11178
local SMALL_BRILLIANT, LARGE_BRILLIANT = 14343, 14344
local NEXUS_CRYSTAL = 20725

-- Uncommon (green) items, one band per classic item level range. Armor
-- leans on dust (about 75 percent of the band's chance, essence about
-- 20, shard about 5); weapons swap the dust and essence weights.
local GREEN_ARMOR = {
    { max = 15, outcomes = {
        { itemID = STRANGE_DUST, chance = 0.75, minCount = 2, maxCount = 4 },
        { itemID = LESSER_MAGIC, chance = 0.20, minCount = 1, maxCount = 2 },
        { itemID = SMALL_GLIMMERING, chance = 0.05, minCount = 1, maxCount = 1 },
    } },
    { max = 20, outcomes = {
        { itemID = STRANGE_DUST, chance = 0.75, minCount = 2, maxCount = 4 },
        { itemID = GREATER_MAGIC, chance = 0.20, minCount = 1, maxCount = 1 },
        { itemID = SMALL_GLIMMERING, chance = 0.05, minCount = 1, maxCount = 1 },
    } },
    { max = 25, outcomes = {
        { itemID = SOUL_DUST, chance = 0.75, minCount = 2, maxCount = 4 },
        { itemID = LESSER_ASTRAL, chance = 0.20, minCount = 1, maxCount = 2 },
        { itemID = LARGE_GLIMMERING, chance = 0.05, minCount = 1, maxCount = 1 },
    } },
    { max = 30, outcomes = {
        { itemID = SOUL_DUST, chance = 0.75, minCount = 2, maxCount = 4 },
        { itemID = GREATER_ASTRAL, chance = 0.20, minCount = 1, maxCount = 1 },
        { itemID = SMALL_GLOWING, chance = 0.05, minCount = 1, maxCount = 1 },
    } },
    { max = 35, outcomes = {
        { itemID = VISION_DUST, chance = 0.75, minCount = 2, maxCount = 4 },
        { itemID = LESSER_MYSTIC, chance = 0.20, minCount = 1, maxCount = 2 },
        { itemID = LARGE_GLOWING, chance = 0.05, minCount = 1, maxCount = 1 },
    } },
    { max = 40, outcomes = {
        { itemID = VISION_DUST, chance = 0.75, minCount = 2, maxCount = 4 },
        { itemID = GREATER_MYSTIC, chance = 0.20, minCount = 1, maxCount = 1 },
        { itemID = SMALL_RADIANT, chance = 0.05, minCount = 1, maxCount = 1 },
    } },
    { max = 45, outcomes = {
        { itemID = DREAM_DUST, chance = 0.75, minCount = 2, maxCount = 5 },
        { itemID = LESSER_NETHER, chance = 0.20, minCount = 1, maxCount = 2 },
        { itemID = LARGE_RADIANT, chance = 0.05, minCount = 1, maxCount = 1 },
    } },
    { max = 50, outcomes = {
        { itemID = DREAM_DUST, chance = 0.75, minCount = 2, maxCount = 5 },
        { itemID = GREATER_NETHER, chance = 0.20, minCount = 1, maxCount = 1 },
        { itemID = SMALL_BRILLIANT, chance = 0.05, minCount = 1, maxCount = 1 },
    } },
    { max = 55, outcomes = {
        { itemID = ILLUSION_DUST, chance = 0.75, minCount = 2, maxCount = 5 },
        { itemID = LESSER_ETERNAL, chance = 0.20, minCount = 1, maxCount = 2 },
        { itemID = LARGE_BRILLIANT, chance = 0.05, minCount = 1, maxCount = 1 },
    } },
    { max = 60, outcomes = {
        { itemID = ILLUSION_DUST, chance = 0.75, minCount = 2, maxCount = 5 },
        { itemID = GREATER_ETERNAL, chance = 0.20, minCount = 1, maxCount = 1 },
        { itemID = LARGE_BRILLIANT, chance = 0.05, minCount = 1, maxCount = 1 },
    } },
}

local GREEN_WEAPON = {
    { max = 15, outcomes = {
        { itemID = STRANGE_DUST, chance = 0.20, minCount = 2, maxCount = 3 },
        { itemID = LESSER_MAGIC, chance = 0.75, minCount = 1, maxCount = 2 },
        { itemID = SMALL_GLIMMERING, chance = 0.05, minCount = 1, maxCount = 1 },
    } },
    { max = 20, outcomes = {
        { itemID = STRANGE_DUST, chance = 0.20, minCount = 2, maxCount = 3 },
        { itemID = GREATER_MAGIC, chance = 0.75, minCount = 1, maxCount = 1 },
        { itemID = SMALL_GLIMMERING, chance = 0.05, minCount = 1, maxCount = 1 },
    } },
    { max = 25, outcomes = {
        { itemID = SOUL_DUST, chance = 0.20, minCount = 2, maxCount = 3 },
        { itemID = LESSER_ASTRAL, chance = 0.75, minCount = 1, maxCount = 2 },
        { itemID = LARGE_GLIMMERING, chance = 0.05, minCount = 1, maxCount = 1 },
    } },
    { max = 30, outcomes = {
        { itemID = SOUL_DUST, chance = 0.20, minCount = 2, maxCount = 3 },
        { itemID = GREATER_ASTRAL, chance = 0.75, minCount = 1, maxCount = 1 },
        { itemID = SMALL_GLOWING, chance = 0.05, minCount = 1, maxCount = 1 },
    } },
    { max = 35, outcomes = {
        { itemID = VISION_DUST, chance = 0.20, minCount = 2, maxCount = 3 },
        { itemID = LESSER_MYSTIC, chance = 0.75, minCount = 1, maxCount = 2 },
        { itemID = LARGE_GLOWING, chance = 0.05, minCount = 1, maxCount = 1 },
    } },
    { max = 40, outcomes = {
        { itemID = VISION_DUST, chance = 0.20, minCount = 2, maxCount = 3 },
        { itemID = GREATER_MYSTIC, chance = 0.75, minCount = 1, maxCount = 1 },
        { itemID = SMALL_RADIANT, chance = 0.05, minCount = 1, maxCount = 1 },
    } },
    { max = 45, outcomes = {
        { itemID = DREAM_DUST, chance = 0.20, minCount = 2, maxCount = 3 },
        { itemID = LESSER_NETHER, chance = 0.75, minCount = 1, maxCount = 2 },
        { itemID = LARGE_RADIANT, chance = 0.05, minCount = 1, maxCount = 1 },
    } },
    { max = 50, outcomes = {
        { itemID = DREAM_DUST, chance = 0.20, minCount = 2, maxCount = 3 },
        { itemID = GREATER_NETHER, chance = 0.75, minCount = 1, maxCount = 1 },
        { itemID = SMALL_BRILLIANT, chance = 0.05, minCount = 1, maxCount = 1 },
    } },
    { max = 55, outcomes = {
        { itemID = ILLUSION_DUST, chance = 0.20, minCount = 2, maxCount = 3 },
        { itemID = LESSER_ETERNAL, chance = 0.75, minCount = 1, maxCount = 2 },
        { itemID = LARGE_BRILLIANT, chance = 0.05, minCount = 1, maxCount = 1 },
    } },
    { max = 60, outcomes = {
        { itemID = ILLUSION_DUST, chance = 0.20, minCount = 2, maxCount = 3 },
        { itemID = GREATER_ETERNAL, chance = 0.75, minCount = 1, maxCount = 1 },
        { itemID = LARGE_BRILLIANT, chance = 0.05, minCount = 1, maxCount = 1 },
    } },
}

-- Rare (blue) items: the shard of the item's own band, one per range.
local BLUE = {
    { max = 20, outcomes = {
        { itemID = SMALL_GLIMMERING, chance = 1, minCount = 1, maxCount = 2 },
    } },
    { max = 25, outcomes = {
        { itemID = LARGE_GLIMMERING, chance = 1, minCount = 1, maxCount = 2 },
    } },
    { max = 30, outcomes = {
        { itemID = SMALL_GLOWING, chance = 1, minCount = 1, maxCount = 2 },
    } },
    { max = 35, outcomes = {
        { itemID = LARGE_GLOWING, chance = 1, minCount = 1, maxCount = 2 },
    } },
    { max = 40, outcomes = {
        { itemID = SMALL_RADIANT, chance = 1, minCount = 1, maxCount = 2 },
    } },
    { max = 45, outcomes = {
        { itemID = LARGE_RADIANT, chance = 1, minCount = 1, maxCount = 2 },
    } },
    { max = 50, outcomes = {
        { itemID = SMALL_BRILLIANT, chance = 1, minCount = 1, maxCount = 2 },
    } },
    { max = 60, outcomes = {
        { itemID = LARGE_BRILLIANT, chance = 1, minCount = 1, maxCount = 2 },
    } },
}

-- Epic (purple) items: large shards low, Nexus Crystal from 56 up.
local EPIC = {
    { max = 30, outcomes = {
        { itemID = LARGE_GLOWING, chance = 1, minCount = 1, maxCount = 2 },
    } },
    { max = 50, outcomes = {
        { itemID = LARGE_RADIANT, chance = 1, minCount = 1, maxCount = 2 },
    } },
    { max = 55, outcomes = {
        { itemID = LARGE_BRILLIANT, chance = 1, minCount = 1, maxCount = 2 },
    } },
    { max = 60, outcomes = {
        { itemID = NEXUS_CRYSTAL, chance = 1, minCount = 1, maxCount = 2 },
    } },
}

-- Items made by Enchanting cannot be disenchanted: the game refuses.
-- This pinned list holds the wands whose ids are verified; every
-- Enchanting recipe output in ns.Paths is added when this file loads
-- (Paths.lua loads first), so the two cannot drift.
local ENCHANTER_MADE = {
    [11287] = true, -- Lesser Magic Wand
    [11288] = true, -- Greater Magic Wand
    [11289] = true, -- Lesser Mystic Wand
    [217287] = true, -- Greater Mystic Wand
    [247789] = true, -- Novice's Practice Wand
}
if type(ns.Paths) == "table" and type(ns.Paths.entries) == "table" then
    for _, entry in ipairs(ns.Paths.entries) do
        if entry.prof == "Enchanting" and type(entry.out) == "number" then
            ENCHANTER_MADE[entry.out] = true
        end
    end
end

-- True for an item id made by Enchanting. Anything else, including a
-- nil id, is false.
function Disenchant.IsEnchanterMade(itemID)
    return type(itemID) == "number" and ENCHANTER_MADE[itemID] == true
end

-- The first band whose top item level covers the item; past the last
-- band (Forever may raise item levels) the last band still answers.
local function bandFor(bands, itemLevel)
    local level = 1
    if type(itemLevel) == "number" and itemLevel > level then
        level = math.floor(itemLevel)
    end
    for _, band in ipairs(bands) do
        if level <= band.max then
            return band
        end
    end
    return bands[#bands]
end

-- The possible disenchant results for one item: a list of
-- { itemID, chance, minCount, maxCount }. Empty for anything that
-- cannot be disenchanted: unknown or sub-uncommon quality, or a nil
-- isWeapon (callers gate armor and weapons through EquipLocKind first).
-- The returned tables are copies, so callers can hold on to them.
-- An itemID made by Enchanting gives nothing too.
function Disenchant.Outcomes(quality, itemLevel, isWeapon, itemID)
    if Disenchant.IsEnchanterMade(itemID) then
        return {}
    end
    if type(quality) ~= "number" or quality < 2 or quality > 4 then
        return {}
    end
    if quality == 2 and isWeapon == nil then
        return {}
    end
    local bands
    if quality == 2 then
        bands = isWeapon and GREEN_WEAPON or GREEN_ARMOR
    elseif quality == 3 then
        bands = BLUE
    else
        bands = EPIC
    end
    local outcomes = {}
    for _, outcome in ipairs(bandFor(bands, itemLevel).outcomes) do
        outcomes[#outcomes + 1] = {
            itemID = outcome.itemID,
            chance = outcome.chance,
            minCount = outcome.minCount,
            maxCount = outcome.maxCount,
        }
    end
    return outcomes
end

-- The average material value in copper: each outcome weighs its average
-- count by its chance. Any material without a price makes the whole
-- estimate unknown, so the caller can show nothing instead of a wrong
-- number.
function Disenchant.ExpectedValue(outcomes, priceOf)
    if type(outcomes) ~= "table" or #outcomes == 0 or type(priceOf) ~= "function" then
        return nil
    end
    local total = 0
    for _, outcome in ipairs(outcomes) do
        local price = priceOf(outcome.itemID)
        if type(price) ~= "number" then
            return nil
        end
        local count = (outcome.minCount + outcome.maxCount) / 2
        total = total + outcome.chance * count * price
    end
    return total
end

-- Where an item sits: "weapon", "armor", or nil for anything that takes
-- no enchant (bags, consumables, the rest). equipLoc comes from
-- GetItemInfo and is an empty string for non-equipment.
local WEAPON_EQUIP_LOCS = {
    INVTYPE_WEAPON = true,
    INVTYPE_2HWEAPON = true,
    INVTYPE_RANGED = true,
    INVTYPE_RANGEDRIGHT = true,
    INVTYPE_WEAPONMAINHAND = true,
    INVTYPE_WEAPONOFFHAND = true,
    INVTYPE_THROWN = true,
}

local ARMOR_EQUIP_LOCS = {
    INVTYPE_HEAD = true,
    INVTYPE_SHOULDER = true,
    INVTYPE_BODY = true,
    INVTYPE_CHEST = true,
    INVTYPE_ROBE = true,
    INVTYPE_WAIST = true,
    INVTYPE_LEGS = true,
    INVTYPE_FEET = true,
    INVTYPE_WRIST = true,
    INVTYPE_HANDS = true,
    INVTYPE_FINGER = true,
    INVTYPE_NECK = true,
    INVTYPE_TRINKET = true,
    INVTYPE_HOLDABLE = true,
    INVTYPE_SHIELD = true,
}

function Disenchant.EquipLocKind(equipLoc)
    if type(equipLoc) ~= "string" or equipLoc == "" then
        return nil
    end
    if WEAPON_EQUIP_LOCS[equipLoc] then
        return "weapon"
    end
    if ARMOR_EQUIP_LOCS[equipLoc] then
        return "armor"
    end
    return nil
end
