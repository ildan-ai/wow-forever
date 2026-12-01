local _, ns = ...

local Gear = {}
ns.Gear = Gear

-- Slots on the character sheet, numbered the way the client numbers the
-- inventory: head 1 through tabard 19. Shirt (4) and tabard (19) carry no
-- equip location a comparison would name, so they are never mapped here.
local SLOT_BY_EQUIP_LOC = {
    INVTYPE_HEAD = { 1 },
    INVTYPE_NECK = { 2 },
    INVTYPE_SHOULDER = { 3 },
    INVTYPE_CHEST = { 5 },
    INVTYPE_ROBE = { 5 },
    INVTYPE_WAIST = { 6 },
    INVTYPE_LEGS = { 7 },
    INVTYPE_FEET = { 8 },
    INVTYPE_WRIST = { 9 },
    INVTYPE_HAND = { 10 },
    INVTYPE_FINGER = { 11, 12 },
    INVTYPE_TRINKET = { 13, 14 },
    INVTYPE_CLOAK = { 15 },
    INVTYPE_WEAPON = { 16 },
    INVTYPE_WEAPONMAINHAND = { 16 },
    INVTYPE_2HWEAPON = { 16, 17 },
    INVTYPE_WEAPONOFFHAND = { 17 },
    INVTYPE_SHIELD = { 17 },
    INVTYPE_HOLDABLE = { 17 },
    INVTYPE_RANGED = { 18 },
    INVTYPE_RANGEDRIGHT = { 18 },
    INVTYPE_THROWN = { 18 },
    INVTYPE_RELIC = { 18 },
}

-- Every slot an item with this equip location could go into, in slot
-- order. Rings, trinkets and off hands list both of their candidates, so
-- the judge can weigh the item against each of them.
function Gear.SlotFor(equipLoc)
    if type(equipLoc) ~= "string" then
        return nil
    end
    local slots = SLOT_BY_EQUIP_LOC[equipLoc]
    if type(slots) ~= "table" then
        return nil
    end
    return slots
end

-- Keep only well formed slot entries, keyed by numeric slot number.
local function sanitizeSlots(source)
    local slots = {}
    if type(source) == "table" then
        for slot, entry in pairs(source) do
            if type(slot) == "number" and type(entry) == "table"
                and type(entry.itemID) == "number" then
                slots[slot] = {
                    itemID = entry.itemID,
                    link = type(entry.link) == "string" and entry.link or nil,
                    itemLevel = type(entry.itemLevel) == "number" and entry.itemLevel or nil,
                    equipLoc = type(entry.equipLoc) == "string" and entry.equipLoc or nil,
                }
            end
        end
    end
    return slots
end

-- enchantMark draws the missing enchant mark and its tooltip line;
-- tooltipLine is the upgrade verdict line on item tooltips.
Gear.SETTING_DEFAULTS = { enchantMark = true, tooltipLine = true }

-- Repairs the settings in place, so a registered Settings panel keeps a
-- live table; a non-boolean value falls back to its default.
local function sanitizeSettings(source)
    local settings = type(source) == "table" and source or {}
    for key, default in pairs(Gear.SETTING_DEFAULTS) do
        if type(settings[key]) ~= "boolean" then
            settings[key] = default
        end
    end
    return settings
end

local function sanitizeRecord(record)
    if type(record) ~= "table" then
        record = {}
    end
    -- The guid mirrors the characters key, so the judge can tell the
    -- logged-in character from a record of somebody else.
    if type(record.guid) ~= "string" then
        record.guid = nil
    end
    if type(record.name) ~= "string" then
        record.name = "Unknown"
    end
    if type(record.surname) ~= "string" then
        record.surname = nil
    end
    if type(record.class) ~= "string" then
        record.class = "UNKNOWN"
    end
    if type(record.level) ~= "number" then
        record.level = 0
    end
    if type(record.lastSeen) ~= "number" then
        record.lastSeen = 0
    end
    -- The client only ever answers yes or no here, so anything else is
    -- treated as the no it never was.
    record.usesAmmo = type(record.usesAmmo) == "boolean" and record.usesAmmo or false
    record.slots = sanitizeSlots(record.slots)
    -- The judge picks a weights row from the saved spec. A malformed
    -- value must fall back to the class default row, not produce a nil
    -- row lookup or crash.
    if type(record.spec) ~= "number" then
        record.spec = nil
    elseif record.spec ~= math.floor(record.spec) or record.spec < 1 or record.spec > 3 then
        record.spec = nil
    end
    if type(record.specPoints) ~= "number" or record.specPoints < 0 then
        record.specPoints = nil
    end
    return record
end

-- Repairs the saved table in place: malformed entries are rebuilt or
-- dropped, but no character is ever discarded.
function Gear.EnsureDB(db)
    if type(db) ~= "table" then
        db = {}
    end
    if type(db.characters) ~= "table" then
        db.characters = {}
    end
    for guid, record in pairs(db.characters) do
        db.characters[guid] = sanitizeRecord(record)
    end
    db.settings = sanitizeSettings(db.settings)
    if type(db.version) ~= "number" then
        db.version = 1
    end
    return db
end
