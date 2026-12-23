local _, ns = ...

local Gear = ns.Gear

local Scan = {}
ns.Scan = Scan

local ADDON_NAME = "MehloGear"

-- Items whose data was not cached when last read: true while a load
-- request is out, false once its ITEM_DATA_LOAD_RESULT arrived. The
-- result can arrive inside the request and the item can still read as not
-- cached, so the re-read must not ask for an answered item again.
local pending = {}

-- A fresh read may ask again for items whose last load did not help.
local function forgetAnswered()
    for itemID, waiting in pairs(pending) do
        if not waiting then
            pending[itemID] = nil
        end
    end
end

-- The spec is the tree with the most points spent, read the way the
-- client exposes trait groups. Tree names are never used.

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
    if ok and cached == false and pending[itemID] ~= false then
        pending[itemID] = true
        pcall(item.RequestLoadItemDataByID, itemID)
    end
end

-- One equipped slot: nil when empty, else the item id, link, item
-- level and equip location of what is worn there. An item whose data
-- is not cached yet is requested so the entry completes when it loads.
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

-- Fresh reads can answer without an item level (the data is still
-- loading), but the saved one stays valid as long as it is the same
-- item: carry it over before the fresh entry overwrites the saved one.
local function keepItemLevel(saved, entry)
    if type(entry) == "table" and type(saved) == "table"
        and entry.itemLevel == nil
        and entry.link ~= nil and saved.link == entry.link then
        entry.itemLevel = saved.itemLevel
    end
    return entry
end

local function currentGuid(api)
    if type(api.UnitGUID) ~= "function" then
        return nil
    end
    return api.UnitGUID("player")
end

-- Read the talent spec from the client. Never raises: returns
-- { status = "ok" | "unsupported" | "unavailable", tree = 1..3 or nil,
--   points = number or nil, talents = three { name, points } or nil }.
-- talents is only present on "ok" when every tree has a displayName.
function Scan.ReadSpec(api)
    -- Unsupported when any of the five trait functions is missing.
    if type(api.GetActiveSpecGroup) ~= "function"
        or type(api.GetCombatConfigIDForSpecGroup) ~= "function"
        or type(api.GetConfigInfo) ~= "function"
        or type(api.GetGroupDisplayInfoByTreeID) ~= "function"
        or type(api.GetGroupCurrencyInfo) ~= "function" then
        return { status = "unsupported", tree = nil, points = nil }
    end
    local ok, groupIndex, configID, configInfo, treeID, displays, groupIDs, currencies
    ok, groupIndex = pcall(api.GetActiveSpecGroup)
    if not ok or type(groupIndex) ~= "number" then
        return { status = "unavailable", tree = nil, points = nil }
    end
    ok, configID = pcall(api.GetCombatConfigIDForSpecGroup, groupIndex)
    if not ok or type(configID) ~= "number" then
        return { status = "unavailable", tree = nil, points = nil }
    end
    ok, configInfo = pcall(api.GetConfigInfo, configID)
    if not ok or type(configInfo) ~= "table" or type(configInfo.treeIDs) ~= "table" then
        return { status = "unavailable", tree = nil, points = nil }
    end
    treeID = configInfo.treeIDs[1]
    if type(treeID) ~= "number" then
        return { status = "unavailable", tree = nil, points = nil }
    end
    ok, displays = pcall(api.GetGroupDisplayInfoByTreeID, treeID)
    if not ok or type(displays) ~= "table" then
        return { status = "unavailable", tree = nil, points = nil }
    end
    local groupIDs = {}
    local names = {}
    for i = 1, #displays do
        local entry = displays[i]
        if type(entry) ~= "table" or type(entry.groupID) ~= "number" then
            return { status = "unavailable", tree = nil, points = nil }
        end
        groupIDs[#groupIDs + 1] = entry.groupID
        if type(entry.displayName) == "string" and entry.displayName ~= "" then
            names[#names + 1] = entry.displayName
        end
    end
    -- Exactly three groups are required.
    if #groupIDs ~= 3 then
        return { status = "unavailable", tree = nil, points = nil }
    end
    ok, currencies = pcall(api.GetGroupCurrencyInfo, configID, groupIDs)
    if not ok or type(currencies) ~= "table" then
        return { status = "unavailable", tree = nil, points = nil }
    end
    -- Build a lookup by traitNodeGroupID.  Groups with no entry have 0.
    local spentByGroup = {}
    for i = 1, #currencies do
        local entry = currencies[i]
        if type(entry) ~= "table" or type(entry.traitNodeGroupID) ~= "number" then
            return { status = "unavailable", tree = nil, points = nil }
        end
        local gid = entry.traitNodeGroupID
        -- Must be one of the three display groupIDs.
        local valid = false
        for j = 1, #groupIDs do
            if groupIDs[j] == gid then
                valid = true
                break
            end
        end
        if not valid then
            return { status = "unavailable", tree = nil, points = nil }
        end
        -- No duplicate traitNodeGroupID.
        if spentByGroup[gid] ~= nil then
            return { status = "unavailable", tree = nil, points = nil }
        end
        if type(entry.currencyInfos) ~= "table" then
            return { status = "unavailable", tree = nil, points = nil }
        end
        local firstInfo = entry.currencyInfos[1]
        if type(firstInfo) ~= "table" or type(firstInfo.spent) ~= "number" then
            return { status = "unavailable", tree = nil, points = nil }
        end
        -- Points spent are a whole count; NaN, negative, fractional or
        -- infinite values are not a talent read.
        local spent = firstInfo.spent
        if not (spent >= 0 and spent < math.huge and spent == math.floor(spent)) then
            return { status = "unavailable", tree = nil, points = nil }
        end
        spentByGroup[gid] = spent
    end
    local spentValues = {}
    for i = 1, #groupIDs do
        spentValues[i] = spentByGroup[groupIDs[i]] or 0
    end
    local total = spentValues[1] + spentValues[2] + spentValues[3]
    -- Talents carry the tree names when all three displayName strings
    -- were read; otherwise there is nothing to record.
    local talents = nil
    if #names == 3 then
        talents = {}
        for i = 1, 3 do
            talents[i] = { name = names[i], points = spentValues[i] }
        end
    end
    -- Tree is the index (1, 2 or 3, in display order) with the strictly
    -- highest spent. When two or more tie for the highest, or the highest
    -- is 0, tree is nil.
    local highest = -1
    local tree = nil
    local unique = true
    for i = 1, 3 do
        if spentValues[i] > highest then
            highest = spentValues[i]
            tree = i
            unique = true
        elseif spentValues[i] == highest then
            unique = false
        end
    end
    if not unique or highest == 0 then
        tree = nil
    end
    return { status = "ok", tree = tree, points = total, talents = talents }
end

-- Write the spec to the database record. Only status "ok" from ReadSpec
-- writes ("unavailable" and "unsupported" leave the record untouched),
-- unless clearOnFailure is true: a non-ok result clears spec, specPoints
-- and talents to nil so the judge falls back to the class default row.
-- When ReadSpec returns "ok", specLevel is set to the character's current
-- level so the judge can tell a stale read (taken at a lower level) from
-- a fresh one with unspent points.
-- Returns the record, or nil when there is no record (no guid).
function Scan.UpdateSpec(db, api, clearOnFailure)
    local record = ensureRecord(db, currentGuid(api))
    if not record then
        return nil
    end
    local result = Scan.ReadSpec(api)
    if result.status == "ok" then
        record.spec = result.tree
        record.specPoints = result.points
        record.talents = result.talents
        if type(record.level) == "number" then
            record.specLevel = record.level
        end
    elseif clearOnFailure then
        record.spec = nil
        record.specPoints = nil
        record.specLevel = nil
        record.talents = nil
    end
    return record
end

-- Set when a stat call answered a hidden (secret) value. Secret values
-- report type "number" but any comparison on them raises, even against
-- themselves, so the secret test must run before any comparison and the
-- partial read must not be saved as if it were complete.
local hiddenRead = false

-- One number from a client call, or nil: the call may be missing, may
-- raise, may answer a non-number or a secret value, or NaN or infinity.
-- The secret test runs before any comparison on the value, because even
-- v == v raises on a hidden value; a hidden answer gives nil for that
-- return and flags the whole read as incomplete.
local function numbers(api, name, ...)
    if type(api[name]) ~= "function" then
        return nil
    end
    local results = { pcall(api[name], ...) }
    if results[1] ~= true then
        return nil
    end
    local out = {}
    for i = 2, 5 do
        local v = results[i]
        -- Any comparison raises on a hidden value, so test it first and
        -- without comparing; only then are the number checks safe.
        if type(api.issecretvalue) == "function" and api.issecretvalue(v) then
            hiddenRead = true
            out[i - 1] = nil
        else
            local good = type(v) == "number" and v == v
                and v ~= math.huge and v ~= -math.huge
            out[i - 1] = good and v or nil
        end
    end
    return out[1], out[2], out[3], out[4]
end

-- A row: value plus the optional base, positive and negative parts.
local function row(value, base, pos, neg)
    if value == nil then
        return nil
    end
    return { value = value, base = base, pos = pos, neg = neg }
end

-- True when a helpful aura could expire, so rate stats may include
-- buffs. A permanent aura reports no expiry (expirationTime 0);
-- anything else may change the rates, so it counts as a buff.
function Scan.HasTemporaryBuff(api)
    -- The secret test must be resolved before any comparison: hidden
    -- values raise on every comparison, even equality against nil.
    local secret = type(api.issecretvalue) == "function" and api.issecretvalue or nil
    if type(api.GetAuraDataByIndex) ~= "function" then
        return true
    end
    for index = 1, 40 do
        local ok, aura = pcall(api.GetAuraDataByIndex, "player", index, "HELPFUL")
        if not ok then
            return true
        end
        -- A hidden aura cannot be compared, but it might expire, so it
        -- counts as temporary before the nil check can run.
        if secret and secret(aura) then
            return true
        end
        if aura == nil then
            break
        end
        if type(aura) == "table" then
            local expires = aura.expirationTime
            -- The expiry is compared only after the secret test, since
            -- comparing a hidden number raises.
            if secret and secret(expires) then
                return true
            end
            if type(expires) ~= "number" or expires ~= 0 then
                return true
            end
        else
            return true
        end
    end
    return false
end

-- Write the stat snapshot to the database record. Same shape as
-- UpdateSpec: only status "ok" from ReadStats writes. A non-ok read
-- keeps the old snapshot, because "unavailable" (for example while in
-- combat) is a temporary client state, not a change to the character:
-- overwriting the saved stats with nothing would lose good data until
-- the next successful read.
-- Returns the record, or nil when there is no record (no guid).
function Scan.UpdateStats(db, api)
    local record = ensureRecord(db, currentGuid(api))
    if not record then
        return nil
    end
    local result = Scan.ReadStats(api)
    if result.status == "ok" then
        -- Guard against a missing or misbehaving clock: a snapshot
        -- without a timestamp cannot be told apart from a stale one.
        local capturedAt = nil
        if type(api.time) == "function" then
            local ok, t = pcall(api.time)
            if ok and type(t) == "number" then
                capturedAt = t
            end
        end
        if capturedAt then
            record.stats = {
                capturedAt = capturedAt,
                buffs = result.buffs and true or nil,
                rows = result.rows,
            }
        end
    end
    return record
end

-- Read every sheet stat the client can answer. Never raises: returns
-- { status = "ok" | "unsupported" | "unavailable", rows = {...},
--   buffs = boolean }. Rows are keyed by the saved stat key; a row is
-- omitted when its call is missing, errors or answers junk.
function Scan.ReadStats(api)
    if type(api.UnitStat) ~= "function" then
        return { status = "unsupported", rows = {}, buffs = false }
    end
    if type(api.InCombatLockdown) == "function" then
        local ok, inCombat = pcall(api.InCombatLockdown)
        if ok and inCombat == true then
            return { status = "unavailable", rows = {}, buffs = false }
        end
    end
    -- A hidden value anywhere means the read is incomplete; a partial
    -- snapshot must not be saved as if it were the whole character.
    hiddenRead = false
    local rows = {}
    local function put(key, r)
        if r ~= nil then
            rows[key] = r
        end
    end
    -- Attributes: current, effective, positive and negative modifiers.
    local attrKeys = { "STRENGTH", "AGILITY", "STAMINA", "INTELLECT", "SPIRIT" }
    for index = 1, 5 do
        local cur, eff, pos, neg = numbers(api, "UnitStat", "player", index)
        if type(eff) == "number" then
            put(attrKeys[index], row(eff, cur, pos, neg))
        end
    end
    local armorBase, armorEff, _, armorBonus = numbers(api, "UnitArmor", "player")
    if type(armorEff) == "number" then
        put("ARMOR", row(armorEff, armorBase,
            (armorBonus and armorBonus > 0) and armorBonus or nil, nil))
    end
    local defBase, defMod = numbers(api, "UnitDefenseSkill", "player")
    if type(defBase) == "number" and type(defMod) == "number" then
        put("DEFENSE", row(defBase + defMod, defBase,
            defMod > 0 and defMod or nil, defMod < 0 and defMod or nil))
    end
    local apSources = {
        { key = "MELEE_AP", name = "UnitAttackPower" },
        { key = "RANGED_AP", name = "UnitRangedAttackPower" },
    }
    for i = 1, #apSources do
        local ap, apPos, apNeg = numbers(api, apSources[i].name, "player")
        if type(ap) == "number" and type(apPos) == "number" and type(apNeg) == "number" then
            put(apSources[i].key, row(ap + apPos + apNeg, ap, apPos, apNeg))
        end
    end
    local rateRows = {
        { key = "MELEE_CRIT", name = "GetCritChance" },
        { key = "RANGED_CRIT", name = "GetRangedCritChance" },
        { key = "SPELL_CRIT", name = "GetSpellCritChance" },
        { key = "DODGE", name = "GetDodgeChance" },
        { key = "PARRY", name = "GetParryChance" },
        { key = "BLOCK", name = "GetBlockChance" },
    }
    for i = 1, #rateRows do
        put(rateRows[i].key, row((numbers(api, rateRows[i].name))))
    end
    -- Haste follows the game's own character pane: melee reads the larger of
    -- melee haste and ranged haste plus quiver haste; spell haste is its own row.
    local meleeHaste = (numbers(api, "GetMeleeHaste"))
    local rangedHaste, quiverHaste = numbers(api, "GetRangedHaste")
    if type(rangedHaste) == "number" then
        rangedHaste = rangedHaste + (type(quiverHaste) == "number" and quiverHaste or 0)
    end
    local bestHaste = nil
    for _, figure in ipairs({ meleeHaste or false, rangedHaste or false }) do
        if type(figure) == "number" and (bestHaste == nil or figure > bestHaste) then
            bestHaste = figure
        end
    end
    put("MELEE_HASTE", row(bestHaste))
    put("SPELL_HASTE", row((numbers(api, "UnitSpellHaste", "player"))))
    -- Hit needs the rating constant and both calls to answer numbers.
    local hitRows = {
        { key = "MELEE_HIT", rating = "CR_HIT_MELEE", modifier = "GetHitModifier" },
        { key = "RANGED_HIT", rating = "CR_HIT_RANGED", modifier = "GetRangedHitModifier" },
        { key = "SPELL_HIT", rating = "CR_HIT_SPELL", modifier = "GetSpellHitModifier" },
    }
    for i = 1, #hitRows do
        local constant = api[hitRows[i].rating]
        if type(constant) == "number" then
            local bonus = (numbers(api, "GetCombatRatingBonus", constant))
            local modifier = (numbers(api, hitRows[i].modifier))
            if type(bonus) == "number" and type(modifier) == "number" then
                put(hitRows[i].key, row(bonus + modifier))
            end
        end
    end
    put("EXPERTISE", row((numbers(api, "GetExpertise"))))
    -- Spell damage is the weakest school, so no school overshadows the rest.
    local lowest = nil
    for school = 2, 7 do
        local damage = (numbers(api, "GetSpellBonusDamage", school))
        if type(damage) == "number" and (lowest == nil or damage < lowest) then
            lowest = damage
        end
    end
    put("SPELL_DAMAGE", row(lowest))
    put("SPELL_HEALING", row((numbers(api, "GetSpellBonusHealing"))))
    local regenBase = (numbers(api, "GetManaRegen"))
    if type(regenBase) == "number" then
        put("MANA_REGEN", row(regenBase * 5))
    end
    local resKeys = { "RES_HOLY", "RES_FIRE", "RES_NATURE", "RES_FROST", "RES_SHADOW", "RES_ARCANE" }
    for class = 1, 6 do
        local resBase, _, resEff, resBonus = numbers(api, "UnitResistance", "player", class)
        if type(resEff) == "number" then
            put(resKeys[class], row(resEff, resBase,
                (resBonus and resBonus > 0) and resBonus or nil, nil))
        end
    end
    if hiddenRead then
        return { status = "unavailable", rows = {}, buffs = false }
    end
    if next(rows) == nil then
        return { status = "unavailable", rows = {}, buffs = false }
    end
    return { status = "ok", rows = rows, buffs = Scan.HasTemporaryBuff(api) }
end

-- Reads the character's identity and, when asked, every equipped slot.
-- When at least one slot answered, the read slots are merged into the
-- saved ones: readable slots update, slots that returned no item id
-- keep their saved data. Zero filled slots means the client is still
-- loading, and nothing is touched.

-- Only a non-blank string answer replaces the saved zone.
local function saveZone(record, api)
    if type(api.GetRealZoneText) == "function" then
        local zone = api.GetRealZoneText()
        if type(zone) == "string" and zone:match("%S") then
            record.zone = zone
        end
    end
end

function Scan.UpdateCharacter(db, api, parts)
    parts = parts or {}
    local record = ensureRecord(db, currentGuid(api))
    if not record then
        return nil
    end
    if parts.identity then
        if type(api.UnitName) == "function" then
            local name, surname = api.UnitName("player")
            if type(surname) == "string" and surname ~= "" then
                record.surname = surname
            elseif type(name) == "string" and record.name ~= name then
                record.surname = nil
            end
            if type(name) == "string" then
                record.name = name
            end
        end
        if type(api.UnitClass) == "function" then
            local _, classToken = api.UnitClass("player")
            if type(classToken) == "string" then
                record.class = classToken
            end
        end
        -- The race comes back as localized name, file name and id; only a
        -- real string or number replaces what is saved, so a read that
        -- cannot answer never wipes the saved race.
        if type(api.UnitRace) == "function" then
            local ok, raceName, raceFile, raceID = pcall(api.UnitRace, "player")
            if ok and type(raceName) == "string" and raceName ~= "" then
                record.raceName = raceName
            end
            if type(raceFile) == "string" and raceFile ~= "" then
                record.raceFile = raceFile
            end
            if type(raceID) == "number" then
                record.raceID = raceID
            end
        end
        -- The sex is only ever 2 or 3; anything else (an older client or a
        -- half loaded one) leaves the saved value alone.
        if type(api.UnitSex) == "function" then
            local ok, sex = pcall(api.UnitSex, "player")
            if ok and (sex == 2 or sex == 3) then
                record.sex = sex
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
        -- The faction comes from the client as a string; a missing or
        -- odd answer leaves the saved value alone. An empty string or
        -- one made only of whitespace is not a faction either.
        if type(api.UnitFactionGroup) == "function" then
            local faction = api.UnitFactionGroup("player")
            if type(faction) == "string" and faction:match("%S") then
                record.faction = faction
            end
        end
        saveZone(record, api)
        record.lastSeen = api.time()
    end
    if parts.slots then
        local slots, filled = Scan.ReadSlots(api)
        if filled > 0 then
            for slot, entry in pairs(slots) do
                record.slots[slot] = keepItemLevel(record.slots[slot], entry)
            end
        end
    end
    return record
end

-- Read the current zone and save it on the character's record. A missing
-- GetRealZoneText function or a non-string answer leaves the saved zone
-- alone. Returns the record, or nil when there is no current guid.
function Scan.UpdateZone(db, api)
    local record = ensureRecord(db, currentGuid(api))
    if not record then
        return nil
    end
    saveZone(record, api)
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
    record.slots[slot] = keepItemLevel(record.slots[slot], Scan.ReadSlot(api, slot))
    return record
end

-- Finds slots that still have a saved entry but answer nothing now: they
-- were emptied while the addon was off. The merge in UpdateCharacter
-- keeps saved entries for slots that answer nothing, because at login
-- the client can be half loaded, so clearing needs a separate step.
-- Returns a set { [slot] = true }. When the client is still loading
-- (filled == 0) nothing can be trusted yet, so nothing is reported.
function Scan.EmptySavedSlots(db, api)
    local record = ensureRecord(db, currentGuid(api))
    if not record then
        return {}
    end
    local slots, filled = Scan.ReadSlots(api)
    local empty = {}
    if filled == 0 then
        return empty
    end
    for slot in pairs(record.slots) do
        if slots[slot] == nil then
            empty[slot] = true
        end
    end
    return empty
end

-- Raises the saved level after a level up. The event payload (the new
-- level) wins when it is a number above the saved level, because
-- UnitLevel can still answer the old level at event time on Classic-era
-- clients. Otherwise UnitLevel is used. The saved level is never
-- lowered, and specLevel and the spec fields are never touched (unspent
-- talent points are handled by specLevel in the judge). Writes nothing
-- without a current guid or an existing record (fail closed); it must
-- not create a record.
function Scan.UpdateLevel(db, api, eventLevel)
    local guid = currentGuid(api)
    if type(db) ~= "table" or type(db.characters) ~= "table" or type(guid) ~= "string" then
        return nil
    end
    local record = db.characters[guid]
    if type(record) ~= "table" then
        return nil
    end
    local saved = record.level
    if type(saved) ~= "number" then
        saved = 0
    end
    local candidate
    if type(eventLevel) == "number" and eventLevel > saved then
        candidate = eventLevel
    elseif type(api.UnitLevel) == "function" then
        local ul = api.UnitLevel("player")
        if type(ul) == "number" then
            candidate = ul
        end
    end
    if type(candidate) == "number" and candidate > saved then
        record.level = candidate
    end
    return record
end

-- Globals are read lazily so loading this file never calls the client
-- API, and so tests can run before any of these exist.
local function buildApi()
    local specInfo = _G.C_SpecializationInfo or {}
    local traits = _G.C_Traits or {}
    return {
        GetInventoryItemLink = _G.GetInventoryItemLink,
        GetInventoryItemID = _G.GetInventoryItemID,
        C_Item = _G.C_Item or {},
        UnitGUID = _G.UnitGUID,
        UnitName = _G.UnitName,
        UnitClass = _G.UnitClass,
        UnitRace = _G.UnitRace,
        UnitSex = _G.UnitSex,
        UnitLevel = _G.UnitLevel,
        UnitUsesAmmo = _G.UnitUsesAmmo,
        UnitFactionGroup = _G.UnitFactionGroup,
        GetRealZoneText = _G.GetRealZoneText,
        time = _G.time,
        INVSLOT_FIRST_EQUIPPED = _G.INVSLOT_FIRST_EQUIPPED,
        INVSLOT_LAST_EQUIPPED = _G.INVSLOT_LAST_EQUIPPED,
        INVSLOT_AMMO = _G.INVSLOT_AMMO,
        GetActiveSpecGroup = specInfo.GetActiveSpecGroup,
        GetCombatConfigIDForSpecGroup = specInfo.GetCombatConfigIDForSpecGroup,
        GetConfigInfo = traits.GetConfigInfo,
        GetGroupDisplayInfoByTreeID = traits.GetGroupDisplayInfoByTreeID,
        GetGroupCurrencyInfo = traits.GetGroupCurrencyInfo,
        UnitStat = _G.UnitStat,
        UnitArmor = _G.UnitArmor,
        UnitAttackPower = _G.UnitAttackPower,
        UnitRangedAttackPower = _G.UnitRangedAttackPower,
        UnitDefenseSkill = _G.UnitDefenseSkill,
        UnitResistance = _G.UnitResistance,
        GetCritChance = _G.GetCritChance,
        GetRangedCritChance = _G.GetRangedCritChance,
        GetSpellCritChance = _G.GetSpellCritChance,
        GetDodgeChance = _G.GetDodgeChance,
        GetParryChance = _G.GetParryChance,
        GetBlockChance = _G.GetBlockChance,
        GetSpellBonusDamage = _G.GetSpellBonusDamage,
        GetSpellBonusHealing = _G.GetSpellBonusHealing,
        GetManaRegen = _G.GetManaRegen,
        GetExpertise = _G.GetExpertise,
        GetMeleeHaste = _G.GetMeleeHaste,
        GetRangedHaste = _G.GetRangedHaste,
        UnitSpellHaste = _G.UnitSpellHaste,
        GetCombatRatingBonus = _G.GetCombatRatingBonus,
        GetHitModifier = _G.GetHitModifier,
        GetRangedHitModifier = _G.GetRangedHitModifier,
        GetSpellHitModifier = _G.GetSpellHitModifier,
        InCombatLockdown = _G.InCombatLockdown,
        issecretvalue = _G.issecretvalue,
        CR_HIT_MELEE = _G.CR_HIT_MELEE,
        CR_HIT_RANGED = _G.CR_HIT_RANGED,
        CR_HIT_SPELL = _G.CR_HIT_SPELL,
        GetAuraDataByIndex = (_G.C_UnitAuras or {}).GetAuraDataByIndex,
    }
end

-- A snapshot of the logged-in character's stats read right now, for the
-- window to show while it is open. Nothing is saved here; the window
-- reads this itself and the saved snapshot comes from UpdateStats.
function Scan.LiveStats()
    local api = buildApi()
    local result = Scan.ReadStats(api)
    if result.status ~= "ok" or type(api.time) ~= "function" then
        return nil
    end
    return {
        capturedAt = api.time(),
        buffs = result.buffs and true or nil,
        rows = result.rows,
    }
end

local function currentDB()
    if not ns.db then
        ns.db = Gear.EnsureDB(_G.MehloGearDB)
        _G.MehloGearDB = ns.db
    end
    return ns.db
end

local statsPending = false

-- Reads the stats once, out of combat. In combat the read waits for
-- PLAYER_REGEN_ENABLED, because the client hides stat values then.
local function captureStats()
    local api = buildApi()
    if type(api.InCombatLockdown) == "function" and api.InCombatLockdown() then
        statsPending = true
        return
    end
    statsPending = false
    Scan.UpdateStats(currentDB(), api)
    if ns.UI and ns.UI.Refresh then
        ns.UI.Refresh()
    end
end

-- Many equipment events arrive together at login; one pending read
-- covers them all.
local function scheduleStats(delay)
    if statsPending then
        return
    end
    statsPending = true
    local timer = _G.C_Timer
    if timer and timer.After then
        timer.After(delay, captureStats)
    else
        captureStats()
    end
end

-- The stash scan needs the same character data the sheet records, so
-- every event that changes the character record asks Stash for a
-- re-run. A missing or half-loaded Stash must not raise.
local function requestStash()
    if ns.Stash and ns.Stash.Request then
        ns.Stash.Request()
    end
end

-- Gear can be unreadable right as the world opens, so identity and the
-- full slot read wait a second when the timer API exists, and run at
-- once when it does not.
local function readSoon()
    -- A slot that answers nothing at the first read may just be the
    -- client still loading, so the empty result is confirmed with a
    -- second read after EMPTY_CONFIRM_DELAY seconds before a saved
    -- entry is cleared.
    local EMPTY_CONFIRM_DELAY = 5
    local function run()
        local db = currentDB()
        local api = buildApi()
        forgetAnswered()
        Scan.UpdateCharacter(db, api, { identity = true, slots = true })
        Scan.UpdateSpec(db, api)
        scheduleStats(2)
        requestStash()
        local empty = Scan.EmptySavedSlots(db, api)
        if next(empty) ~= nil then
            local timer = _G.C_Timer
            if timer and timer.After then
                timer.After(EMPTY_CONFIRM_DELAY, function()
                    local db2 = currentDB()
                    local api2 = buildApi()
                    local still = Scan.EmptySavedSlots(db2, api2)
                    local record = db2.characters[currentGuid(api2)]
                    if type(record) ~= "table" or type(record.slots) ~= "table" then
                        return
                    end
                    local cleared = false
                    for slot in pairs(empty) do
                        if still[slot] then
                            record.slots[slot] = nil
                            cleared = true
                        end
                    end
                    if cleared then
                        requestStash()
                        if ns.UI and ns.UI.Refresh then
                            ns.UI.Refresh()
                        end
                    end
                end)
            end
            -- Without a timer there is no way to wait, so nothing is cleared.
        end
    end
    local timer = _G.C_Timer
    if timer and timer.After then
        timer.After(1, run)
    else
        run()
    end
end

local rereadPending = false

-- One full slot read covers every load result that arrives together. It
-- waits for the running read to finish, because that read would otherwise
-- save its older, half loaded entries over the complete ones.
local function rereadSlotsSoon()
    if rereadPending then
        return
    end
    rereadPending = true
    local function run()
        rereadPending = false
        Scan.UpdateCharacter(currentDB(), buildApi(), { slots = true })
        requestStash()
    end
    local timer = _G.C_Timer
    if timer and timer.After then
        timer.After(0, run)
    else
        run()
    end
end

local REGISTERED_EVENTS = {
    "ADDON_LOADED",
    "PLAYER_ENTERING_WORLD",
    "PLAYER_EQUIPMENT_CHANGED",
    "ITEM_DATA_LOAD_RESULT",
    "TRAIT_CONFIG_UPDATED",
    "PLAYER_TALENT_UPDATE",
    "PLAYER_LEVEL_UP",
    "ZONE_CHANGED_NEW_AREA",
    "PLAYER_REGEN_ENABLED",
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
        forgetAnswered()
        Scan.UpdateSlot(currentDB(), buildApi(), arg1)
        scheduleStats(1)
        requestStash()
        return
    end
    if event == "ITEM_DATA_LOAD_RESULT" then
        if pending[arg1] then
            pending[arg1] = false
            rereadSlotsSoon()
        end
        return
    end
    -- Talent-change events: a failed read must not leave the old tree's
    -- weights in use, so clearOnFailure is true.
    if event == "TRAIT_CONFIG_UPDATED" or event == "PLAYER_TALENT_UPDATE" then
        Scan.UpdateSpec(currentDB(), buildApi(), true)
        scheduleStats(1)
        requestStash()
        return
    end
    if event == "PLAYER_LEVEL_UP" then
        local db = currentDB()
        local api = buildApi()
        if Scan.UpdateLevel(db, api, arg1) then
            -- The tree does not change on a ding. A good read stamps specLevel with the new level so the judge keeps the tree; a failed read leaves the saved spec, and the judge then falls back to the default row. Only when a saved record exists, because UpdateSpec would create one.
            Scan.UpdateSpec(db, api, false)
            scheduleStats(1)
            requestStash()
        end
        return
    end
    if event == "PLAYER_REGEN_ENABLED" then
        if statsPending then
            captureStats()
        end
        return
    end
    if event == "ZONE_CHANGED_NEW_AREA" then
        Scan.UpdateZone(currentDB(), buildApi())
        if ns.UI and ns.UI.Refresh then
            ns.UI.Refresh()
        end
        return
    end
end

-- The frame is the addon's own, never a Blizzard one; the guard keeps
-- the file loadable where CreateFrame does not exist (the test runner).
-- TRAIT_CONFIG_UPDATED, PLAYER_TALENT_UPDATE and PLAYER_LEVEL_UP may
-- not exist on older clients, so their registration is wrapped in pcall.
if _G.CreateFrame then
    local frame = _G.CreateFrame("Frame")
    for index = 1, #REGISTERED_EVENTS do
        local name = REGISTERED_EVENTS[index]
        if name == "TRAIT_CONFIG_UPDATED" or name == "PLAYER_TALENT_UPDATE" or name == "PLAYER_LEVEL_UP" then
            pcall(frame.RegisterEvent, frame, name)
        else
            frame:RegisterEvent(name)
        end
    end
    frame:SetScript("OnEvent", handleEvent)
end
