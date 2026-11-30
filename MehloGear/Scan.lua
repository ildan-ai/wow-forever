local _, ns = ...

local Gear = ns.Gear

local Scan = {}
ns.Scan = Scan

local ADDON_NAME = "MehloGear"

-- Items whose data was not cached when last read; when their
-- ITEM_DATA_LOAD_RESULT arrives, the entry is read again with the full
-- item data present.
local pending = {}

-- The actual item level of an equipped item, from the link when there
-- is one and the id otherwise. An item that is not cached yet has no
-- level; the load request fills it in later.
local function detailedItemLevel(item, itemID, link)
    if type(item.GetDetailedItemLevelInfo) ~= "function" then
        return nil
    end
    local ok, level = pcall(item.GetDetailedItemLevelInfo, link or itemID)
    if ok and type(level) == "number" then
        return level
    end
    return nil
end

-- The equip location, the fourth return of GetItemInfoInstant; the
-- judge needs it to tell a two-hander from one-hand gear.
local function instantEquipLoc(item, itemID, link)
    if type(item.GetItemInfoInstant) ~= "function" then
        return nil
    end
    local ok, _, _, _, equipLoc = pcall(item.GetItemInfoInstant, itemID or link)
    if ok and type(equipLoc) == "string" then
        return equipLoc
    end
    return nil
end

-- Items arrive half loaded: the id is there, the stats are not. Those
-- get a load request, and ITEM_DATA_LOAD_RESULT completes their entry.
local function requestIfUncached(item, itemID)
    if type(itemID) ~= "number"
        or type(item.IsItemDataCachedByID) ~= "function"
        or type(item.RequestLoadItemDataByID) ~= "function" then
        return
    end
    local ok, cached = pcall(item.IsItemDataCachedByID, itemID)
    if ok and cached == false then
        pending[itemID] = true
        pcall(item.RequestLoadItemDataByID, itemID)
    end
end

-- One equipped slot: nil when empty, else the item id, link and item
-- level of what is worn there.
function Scan.ReadSlot(api, slot)
    local link = api.GetInventoryItemLink("player", slot)
    local itemID = api.GetInventoryItemID("player", slot)
    if not (itemID or link) then
        return nil
    end
    local item = api.C_Item or {}
    requestIfUncached(item, itemID)
    return {
        itemID = type(itemID) == "number" and itemID or nil,
        link = type(link) == "string" and link or nil,
        itemLevel = detailedItemLevel(item, itemID, link),
        equipLoc = instantEquipLoc(item, itemID, link),
    }
end

-- Every equipped slot, 1 to 19, shirt and tabard included: they are
-- recorded too, only comparisons skip them. The ammo slot (0) is read
-- as well but never counts as filled, so a read where only the ammo
-- answers cannot be mistaken for a loaded client and wipe the saved
-- gear. The count of filled slots comes back as well, so an unreadable
-- read can be told apart from a bare character.
function Scan.ReadSlots(api)
    local slots = {}
    local filled = 0
    local firstSlot = api.INVSLOT_FIRST_EQUIPPED or 1
    local lastSlot = api.INVSLOT_LAST_EQUIPPED or 19
    for slot = firstSlot, lastSlot do
        local entry = Scan.ReadSlot(api, slot)
        if entry then
            slots[slot] = entry
            filled = filled + 1
        end
    end
    local ammoSlot = api.INVSLOT_AMMO or 0
    local ammoEntry = Scan.ReadSlot(api, ammoSlot)
    if ammoEntry then
        slots[ammoSlot] = ammoEntry
    end
    return slots, filled
end

local function ensureRecord(db, guid)
    if type(db) ~= "table" or type(guid) ~= "string" then
        return nil
    end
    if type(db.characters) ~= "table" then
        db.characters = {}
    end
    local record = db.characters[guid]
    if type(record) ~= "table" then
        record = { guid = guid, level = 0, lastSeen = 0, slots = {} }
        db.characters[guid] = record
    end
    if record.guid ~= guid then
        record.guid = guid
    end
    if type(record.slots) ~= "table" then
        record.slots = {}
    end
    return record
end

local function currentGuid(api)
    if type(api.UnitGUID) ~= "function" then
        return nil
    end
    return api.UnitGUID("player")
end

-- Reads the character's identity and, when asked, every equipped slot.
-- When at least one slot answered, the read slots are merged into the
-- saved ones: readable slots update, slots that returned no item id
-- keep their saved data. Zero filled slots means the client is still
-- loading, and nothing is touched.
function Scan.UpdateCharacter(db, api, parts)
    parts = parts or {}
    local record = ensureRecord(db, currentGuid(api))
    if not record then
        return nil
    end
    if parts.identity then
        if type(api.UnitName) == "function" then
            local name, surname = api.UnitName("player")
            if type(name) == "string" then
                record.name = name
            end
            if type(surname) == "string" then
                record.surname = surname
            end
        end
        if type(api.UnitClass) == "function" then
            local _, classToken = api.UnitClass("player")
            if type(classToken) == "string" then
                record.class = classToken
            end
        end
        if type(api.UnitLevel) == "function" then
            local level = api.UnitLevel("player")
            if type(level) == "number" then
                record.level = level
            end
        end
        -- Only a plain yes or no is an answer; a missing API (an older
        -- client) or anything else leaves the saved value alone.
        if type(api.UnitUsesAmmo) == "function" then
            local usesAmmo = api.UnitUsesAmmo("player")
            if type(usesAmmo) == "boolean" then
                record.usesAmmo = usesAmmo
            end
        end
        record.lastSeen = api.time()
    end
    if parts.slots then
        local slots, filled = Scan.ReadSlots(api)
        if filled > 0 then
            for slot, entry in pairs(slots) do
                record.slots[slot] = entry
            end
        end
    end
    return record
end

-- PLAYER_EQUIPMENT_CHANGED names the one slot that changed: only that
-- slot is read again, so the rest of the record stays as it was.
function Scan.UpdateSlot(db, api, slot)
    if type(slot) ~= "number" then
        return nil
    end
    local record = ensureRecord(db, currentGuid(api))
    if not record then
        return nil
    end
    record.slots[slot] = Scan.ReadSlot(api, slot)
    return record
end

-- Globals are read lazily so loading this file never calls the client
-- API, and so tests can run before any of these exist.
local function buildApi()
    return {
        GetInventoryItemLink = _G.GetInventoryItemLink,
        GetInventoryItemID = _G.GetInventoryItemID,
        C_Item = _G.C_Item or {},
        UnitGUID = _G.UnitGUID,
        UnitName = _G.UnitName,
        UnitClass = _G.UnitClass,
        UnitLevel = _G.UnitLevel,
        UnitUsesAmmo = _G.UnitUsesAmmo,
        time = _G.time,
        INVSLOT_FIRST_EQUIPPED = _G.INVSLOT_FIRST_EQUIPPED,
        INVSLOT_LAST_EQUIPPED = _G.INVSLOT_LAST_EQUIPPED,
        INVSLOT_AMMO = _G.INVSLOT_AMMO,
        PawnShouldItemLinkHaveUpgradeArrow = _G.PawnShouldItemLinkHaveUpgradeArrow,
        PawnGetItemData = _G.PawnGetItemData,
        PawnIsItemAnUpgrade = _G.PawnIsItemAnUpgrade,
    }
end

local function currentDB()
    if not ns.db then
        ns.db = Gear.EnsureDB(_G.MehloGearDB)
        _G.MehloGearDB = ns.db
    end
    return ns.db
end

-- Gear can be unreadable right as the world opens, so identity and the
-- full slot read wait a second when the timer API exists, and run at
-- once when it does not.
local function readSoon()
    local function run()
        Scan.UpdateCharacter(currentDB(), buildApi(), { identity = true, slots = true })
    end
    local timer = _G.C_Timer
    if timer and timer.After then
        timer.After(1, run)
    else
        run()
    end
end

local REGISTERED_EVENTS = {
    "ADDON_LOADED",
    "PLAYER_ENTERING_WORLD",
    "PLAYER_EQUIPMENT_CHANGED",
    "ITEM_DATA_LOAD_RESULT",
}

local function handleEvent(_, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 == ADDON_NAME then
            currentDB()
        end
        return
    end
    if event == "PLAYER_ENTERING_WORLD" then
        readSoon()
        return
    end
    if event == "PLAYER_EQUIPMENT_CHANGED" then
        Scan.UpdateSlot(currentDB(), buildApi(), arg1)
        return
    end
    if event == "ITEM_DATA_LOAD_RESULT" then
        if pending[arg1] then
            pending[arg1] = nil
            Scan.UpdateCharacter(currentDB(), buildApi(), { slots = true })
        end
        return
    end
end

-- The frame is the addon's own, never a Blizzard one; the guard keeps
-- the file loadable where CreateFrame does not exist (the test runner).
if _G.CreateFrame then
    local frame = _G.CreateFrame("Frame")
    for index = 1, #REGISTERED_EVENTS do
        frame:RegisterEvent(REGISTERED_EVENTS[index])
    end
    frame:SetScript("OnEvent", handleEvent)
end
