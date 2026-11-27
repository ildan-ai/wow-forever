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
-- equipped at all. Returns the slot compared against and its level.
local function lowestSlot(record, slots)
    local bestSlot, bestLevel = nil, nil
    for index = 1, #slots do
        local slot = slots[index]
        local entry = type(record.slots) == "table" and record.slots[slot] or nil
        local level = type(entry) == "table" and type(entry.itemLevel) == "number"
            and entry.itemLevel or 0
        if bestLevel == nil or level < bestLevel then
            bestSlot = slot
            bestLevel = level
        end
    end
    return bestSlot, bestLevel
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
local function itemLevelVerdict(record, item, slots)
    local slot, lowest = lowestSlot(record, slots)
    if not slot then
        return { verdict = "unknown", source = "itemlevel", percent = nil, delta = nil, slot = nil }
    end
    local itemLevel = type(item.itemLevel) == "number" and item.itemLevel or 0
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

-- Pawn only judges the logged-in character. A record without a guid, or
-- a client that cannot name the current one, counts as the current
-- character, since that is who is in front of the screen.
local function isCurrentCharacter(api, record)
    if type(record.guid) ~= "string" or type(api.UnitGUID) ~= "function" then
        return true
    end
    local ok, guid = pcall(api.UnitGUID, "player")
    if not ok or type(guid) ~= "string" then
        return true
    end
    return guid == record.guid
end

-- Is item better for the character in record? item holds
-- { link, itemLevel, equipLoc }; the verdict names its source.
function Gear.Judge(api, record, item)
    if type(item) ~= "table" then
        return nil
    end
    record = type(record) == "table" and record or {}
    local slots = Gear.SlotFor(item.equipLoc) or {}
    if not isCurrentCharacter(api, record) then
        return itemLevelVerdict(record, item, slots)
    end
    local answer = pawnVerdict(api, record, item, slots)
    if answer then
        return answer
    end
    return itemLevelVerdict(record, item, slots)
end
