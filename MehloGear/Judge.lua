local _, ns = ...

local Gear = ns.Gear

-- The judge answers "is this item better for this character". Pawn, the
-- optional addon, is asked first through the api table; without it, or
-- when the record belongs to somebody other than the logged-in
-- character, plain item levels decide. Pawn's globals live only when
-- Pawn is installed, and everything Pawn related runs inside pcall, so
-- an error there is treated exactly like "cannot answer yet".

-- The weakest equipped item among the candidate slots sets the bar: the
-- lowest item level wins, and an empty candidate slot counts as nothing
-- equipped at all. Returns the slot compared against and its level. When
-- a candidate item is equipped but has no item level yet the bar is nil:
-- "unknown".
local function lowestSlot(record, slots)
    local bestSlot, bestLevel = nil, nil
    local unknown = nil
    for index = 1, #slots do
        local slot = slots[index]
        local entry = type(record.slots) == "table" and record.slots[slot] or nil
        local level
        if type(entry) == "table" then
            level = type(entry.itemLevel) == "number" and entry.itemLevel or nil
            if level == nil then
                unknown = true
            end
        else
            level = 0
        end
        if bestLevel == nil or level < bestLevel then
            bestSlot = slot
            bestLevel = level
        end
    end
    if unknown then
        return bestSlot, nil
    end
    return bestSlot, bestLevel
end

-- For two-handers the bar is the highest item level worn in either hand,
-- and when both hands are filled the verdict replaces both slots.
local function twoHandSlot(record)
    local s1, s2 = 16, 17
    local e1 = type(record.slots) == "table" and record.slots[s1] or nil
    local e2 = type(record.slots) == "table" and record.slots[s2] or nil
    local l1, l1known
    if type(e1) == "table" then
        l1known = true
        l1 = type(e1.itemLevel) == "number" and e1.itemLevel or nil
    else
        l1known = false
        l1 = 0
    end
    local l2, l2known
    if type(e2) == "table" then
        l2known = true
        l2 = type(e2.itemLevel) == "number" and e2.itemLevel or nil
    else
        l2known = false
        l2 = 0
    end
    if (l1known and l1 == nil) or (l2known and l2 == nil) then
        return s1, nil
    end
    if l2 > l1 then
        return s2, l2
    end
    return s1, l1
end

-- The best PercentUpgrade in an upgrade list: 0.15 means 15% better.
local function bestPercent(upgradeInfo)
    local best = nil
    if type(upgradeInfo) == "table" then
        for index = 1, #upgradeInfo do
            local info = upgradeInfo[index]
            if type(info) == "table" and type(info.PercentUpgrade) == "number" then
                if best == nil or info.PercentUpgrade > best then
                    best = info.PercentUpgrade
                end
            end
        end
    end
    return best
end

-- The candidate slot Pawn upgraded from, found by matching the
-- ExistingItemLink of the upgrade info against the equipped links.
local function pawnSlot(record, slots, upgradeInfo)
    if type(upgradeInfo) == "table" then
        for index = 1, #upgradeInfo do
            local info = upgradeInfo[index]
            local existing = type(info) == "table" and info.ExistingItemLink or nil
            if type(existing) == "string" and type(record.slots) == "table" then
                for slotIndex = 1, #slots do
                    local entry = record.slots[slots[slotIndex]]
                    if type(entry) == "table" and entry.link == existing then
                        return slots[slotIndex]
                    end
                end
            end
        end
    end
    return lowestSlot(record, slots)
end

-- The item level answer, used without Pawn and for other characters'
-- records: higher than the weakest equipped candidate is an upgrade,
-- otherwise it is not. An empty slot makes any item level a win there.
-- A candidate with no item level yet is "unknown", as is an equipped
-- item without one. Two-hand weapons compare against the main hand
-- and off hand together.
local function itemLevelVerdict(record, item, slots, equipLoc)
    -- Swapping the two-hander for one-hand gear is not an item-level comparison.
    local mainHand = type(record.slots) == "table" and record.slots[16] or nil
    if type(mainHand) == "table" and mainHand.equipLoc == "INVTYPE_2HWEAPON"
        and (equipLoc == "INVTYPE_SHIELD" or equipLoc == "INVTYPE_HOLDABLE"
            or equipLoc == "INVTYPE_WEAPONOFFHAND" or equipLoc == "INVTYPE_WEAPON"
            or equipLoc == "INVTYPE_WEAPONMAINHAND") then
        return { verdict = "not", source = "itemlevel", percent = nil, delta = nil, slot = 16 }
    end
    local slot, lowest
    if equipLoc == "INVTYPE_2HWEAPON" then
        slot, lowest = twoHandSlot(record)
    else
        slot, lowest = lowestSlot(record, slots)
    end
    if not slot then
        return { verdict = "unknown", source = "itemlevel", percent = nil, delta = nil, slot = nil }
    end
    if lowest == nil then
        return { verdict = "unknown", source = "itemlevel", percent = nil, delta = nil, slot = slot }
    end
    if type(item.itemLevel) ~= "number" then
        return { verdict = "unknown", source = "itemlevel", percent = nil, delta = nil, slot = slot }
    end
    local itemLevel = item.itemLevel
    local delta = itemLevel - lowest
    if delta > 0 then
        return { verdict = "upgrade", source = "itemlevel", percent = nil, delta = delta, slot = slot }
    end
    return { verdict = "not", source = "itemlevel", percent = nil, delta = delta, slot = slot }
end

-- Pawn's answer for the logged-in character, or nil when Pawn is not
-- around: the upgrade arrow decides the verdict, the upgrade info adds
-- the best percent and the compared slot when it is available.
local function pawnVerdict(api, record, item, slots)
    local arrow = api.PawnShouldItemLinkHaveUpgradeArrow
    if type(arrow) ~= "function" then
        return nil
    end
    local ok, answer = pcall(arrow, item.link, true)
    if not ok or (answer ~= true and answer ~= false) then
        return { verdict = "unknown", source = "pawn", percent = nil, delta = nil,
            slot = lowestSlot(record, slots) }
    end
    if answer == false then
        return { verdict = "not", source = "pawn", percent = nil, delta = nil,
            slot = lowestSlot(record, slots) }
    end
    local upgradeInfo = nil
    if type(api.PawnGetItemData) == "function" and type(api.PawnIsItemAnUpgrade) == "function" then
        local dataOk, itemTable = pcall(api.PawnGetItemData, item.link)
        if dataOk and type(itemTable) == "table" then
            local listOk, list = pcall(api.PawnIsItemAnUpgrade, itemTable)
            if listOk then
                upgradeInfo = list
            end
        end
    end
    return { verdict = "upgrade", source = "pawn",
        percent = bestPercent(upgradeInfo), delta = nil,
        slot = pawnSlot(record, slots, upgradeInfo) }
end

-- Pawn only judges the logged-in character. When the record has no guid,
-- or the client cannot name the current one, or they do not match, the
-- item level path answers instead of Pawn. Every value must be present
-- and equal for Pawn to be used.
local function isCurrentCharacter(api, record)
    if type(record.guid) ~= "string" then
        return false
    end
    if type(api.UnitGUID) ~= "function" then
        return false
    end
    local ok, guid = pcall(api.UnitGUID, "player")
    if not ok or type(guid) ~= "string" then
        return false
    end
    return guid == record.guid
end

-- Profession tools are not weapons to judge. The numbers are used
-- instead of Enum lookups so the tests need no Enum stub: 2 is
-- Enum.ItemClass.Weapon, 14 is Enum.ItemWeaponSubclass.Generic
-- (Miscellaneous: mining picks and similar) and 20 is
-- Enum.ItemWeaponSubclass.Fishingpole.
local function isTool(item)
    if item.classID ~= 2 then
        return false
    end
    return item.subclassID == 14 or item.subclassID == 20
end

-- Is item better for the character in record? item holds
-- { itemID, link, itemLevel, equipLoc, minLevel }; the verdict names
-- its source. nil means no verdict, including when the item requires
-- a higher level than the character has.
function Gear.Judge(api, record, item)
    if type(item) ~= "table" then
        return nil
    end
    if isTool(item) then
        return nil
    end
    record = type(record) == "table" and record or {}
    -- An item above the character's level cannot be worn, so calling
    -- it an upgrade would be wrong.
    if type(record.level) == "number" and type(item.minLevel) == "number"
        and item.minLevel > record.level then
        return nil
    end
    local slots = Gear.SlotFor(item.equipLoc) or {}
    -- A piece is never an upgrade over itself, so the worn item's own
    -- tooltip gets no verdict. Declared trade: two copies of one ring
    -- or trinket also say nothing.
    if type(item.itemID) == "number" and type(record.slots) == "table" then
        for i = 1, #slots do
            local worn = record.slots[slots[i]]
            if type(worn) == "table" and worn.itemID == item.itemID then
                return nil
            end
        end
    end
    if not isCurrentCharacter(api, record) then
        return itemLevelVerdict(record, item, slots, item.equipLoc)
    end
    local answer = pawnVerdict(api, record, item, slots)
    if answer then
        return answer
    end
    return itemLevelVerdict(record, item, slots, item.equipLoc)
end
