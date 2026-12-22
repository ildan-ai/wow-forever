local _, ns = ...

local Disenchant = {}
ns.Disenchant = Disenchant

-- Disenchant results for WoW Forever, by item level. The sources, the
-- rows and what each row still lacks live in docs/sources/disenchanting.md.
-- A row answers only when a second Forever source agrees with the
-- primary guide (confirmed = true). An unconfirmed row stays here as a
-- record and answers nothing, so Market gives no disenchant value or
-- advice for it. Blue and epic items have no row at all: no Forever
-- source gives their counts. Chances in an answered row sum to 1.
--
-- Reagent item ids:
--   dusts: Strange 10940, Soul 11083, Vision 11137, Dream 11176,
--          Illusion 16204
--   essences: Lesser/Greater Magic 10938/10939, Astral 10998/11082,
--             Mystic 11134/11135, Nether 11174/11175,
--             Eternal 16202/16203
--   shards: Small/Large Glimmering 10978/11084, Glowing 11138/11139,
--           Radiant 11177/11178, Brilliant 14343/14344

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

-- Green (uncommon) rows, one per item level range, ordered. max is the
-- top item level of the row; the row below it ends one level lower.
-- dust and essence are { itemID, minCount, maxCount }. shard is an item
-- id (always 1 to 1) or nil when the row drops none.
local GREEN_ROWS = {
    { max = 15, confirmed = true,
      dust = { STRANGE_DUST, 1, 2 }, essence = { LESSER_MAGIC, 1, 2 } },
    { max = 20, confirmed = true,
      dust = { STRANGE_DUST, 2, 3 }, essence = { GREATER_MAGIC, 1, 2 },
      shard = SMALL_GLIMMERING },
    { max = 25, confirmed = false,
      dust = { STRANGE_DUST, 4, 6 }, essence = { LESSER_ASTRAL, 1, 2 },
      shard = SMALL_GLIMMERING },
    { max = 30, confirmed = true,
      dust = { SOUL_DUST, 1, 2 }, essence = { GREATER_ASTRAL, 1, 2 },
      shard = LARGE_GLIMMERING },
    { max = 35, confirmed = false,
      dust = { SOUL_DUST, 2, 5 }, essence = { LESSER_MYSTIC, 1, 2 },
      shard = SMALL_GLOWING },
    { max = 40, confirmed = false,
      dust = { VISION_DUST, 1, 2 }, essence = { GREATER_MYSTIC, 1, 2 },
      shard = LARGE_GLOWING },
    { max = 45, confirmed = true,
      dust = { VISION_DUST, 2, 5 }, essence = { LESSER_NETHER, 1, 2 },
      shard = SMALL_RADIANT },
    { max = 50, confirmed = true,
      dust = { DREAM_DUST, 1, 2 }, essence = { GREATER_NETHER, 1, 2 },
      shard = LARGE_RADIANT },
    { max = 55, confirmed = false,
      dust = { DREAM_DUST, 2, 5 }, essence = { LESSER_ETERNAL, 1, 2 },
      shard = SMALL_BRILLIANT },
    { max = 60, confirmed = false,
      dust = { ILLUSION_DUST, 1, 2 }, essence = { GREATER_ETERNAL, 1, 2 },
      shard = LARGE_BRILLIANT },
    { max = 65, confirmed = false,
      dust = { ILLUSION_DUST, 2, 5 }, essence = { GREATER_ETERNAL, 1, 3 },
      shard = LARGE_BRILLIANT },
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

-- The green row that covers an item level, or nil when the level is
-- unknown or above the last row. The lowest row also covers level 1
-- and below.
local function rowFor(itemLevel)
    if type(itemLevel) ~= "number" then
        return nil
    end
    local level = math.floor(itemLevel)
    for _, row in ipairs(GREEN_ROWS) do
        if level <= row.max then
            return row
        end
    end
    return nil
end

-- The possible disenchant results for one item: a list of
-- { itemID, chance, minCount, maxCount }, dust first, then essence,
-- then the shard when the row has one. Armor leans on dust (80 percent
-- with no shard, else 75 with a 20 percent essence and a 5 percent
-- shard); weapons swap the dust and essence shares. Empty for anything
-- that cannot be disenchanted, and empty where no confirmed Forever row
-- covers the item: blue and epic items, an unknown item level, a level
-- above the last row, an unconfirmed row, or a nil isWeapon (callers
-- gate armor and weapons through EquipLocKind first). An itemID made
-- by Enchanting gives nothing too. The returned tables are fresh, so
-- callers can hold on to them.
function Disenchant.Outcomes(quality, itemLevel, isWeapon, itemID)
    if Disenchant.IsEnchanterMade(itemID) then
        return {}
    end
    if quality ~= 2 or isWeapon == nil then
        return {}
    end
    local row = rowFor(itemLevel)
    if row == nil or row.confirmed ~= true then
        return {}
    end
    local dustChance, essenceChance
    if row.shard == nil then
        dustChance, essenceChance = 0.80, 0.20
    else
        dustChance, essenceChance = 0.75, 0.20
    end
    if isWeapon then
        dustChance, essenceChance = essenceChance, dustChance
    end
    local outcomes = {
        { itemID = row.dust[1], chance = dustChance,
          minCount = row.dust[2], maxCount = row.dust[3] },
        { itemID = row.essence[1], chance = essenceChance,
          minCount = row.essence[2], maxCount = row.essence[3] },
    }
    if row.shard ~= nil then
        outcomes[#outcomes + 1] = { itemID = row.shard, chance = 0.05,
            minCount = 1, maxCount = 1 }
    end
    return outcomes
end

-- True when an enchanter could try to disenchant the item (uncommon to
-- epic equipment not made by Enchanting) but Market has no confirmed
-- answer for it. Callers use this to keep the advice from reading as if
-- disenchanting had been compared and lost.
function Disenchant.IsUnsourced(quality, itemLevel, isWeapon, itemID)
    if Disenchant.IsEnchanterMade(itemID) then
        return false
    end
    if type(quality) ~= "number" or quality < 2 or quality > 4 then
        return false
    end
    if isWeapon == nil then
        return false
    end
    return #Disenchant.Outcomes(quality, itemLevel, isWeapon, itemID) == 0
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
    INVTYPE_CLOAK = true,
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
