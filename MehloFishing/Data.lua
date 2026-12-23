local _, ns = ...

local Data = {}

-- Fishing poles in use order: the first one found is equipped and cast, so
-- the list runs from the newest to the oldest pole. The set lets any code ask
-- "is this item id a pole" with one lookup.
Data.POLE_ORDER = { 19970, 19022, 12225, 6367, 6366, 6365, 6256 }
Data.POLES = {}
for index = 1, #Data.POLE_ORDER do
    Data.POLES[Data.POLE_ORDER[index]] = true
end

-- Lures in preference order: the best lure a player holds is equipped.
-- The bonus is the extra fishing skill the lure gives. The set maps a lure
-- id to true for the same single-lookup question the poles get.
Data.LURES = {
    { id = 6533, bonus = 100 },
    { id = 7307, bonus = 75 },
    { id = 6532, bonus = 75 },
    { id = 6530, bonus = 50 },
    { id = 6811, bonus = 50 },
    { id = 6529, bonus = 25 },
}
Data.LURE_IDS = {}
for index = 1, #Data.LURES do
    Data.LURE_IDS[Data.LURES[index].id] = true
end

-- Skill points each pole adds, from memory of Classic data; the effective-
-- skill line cross-checks the sum against the game's own total, so a wrong
-- entry only hides the breakdown.
Data.POLE_BONUS = {
    [6256] = 0,
    [6365] = 5,
    [6366] = 15,
    [6367] = 20,
    [12225] = 3,
    [19022] = 25,
    [19970] = 35,
}

-- The temporary enchant id the weapon reports for each lure item id.
-- 265 was seen in game on a plain Fishing Pole with a +75 modifier, so it
-- is Bright Baubles (item 6532, bonus 75); 266 (item 6533, bonus 100) is
-- inferred from that and not yet seen in game.
Data.LURE_BY_ENCHANT = {
    [263] = 6529,
    [264] = 6530,
    [265] = 6532,
    [266] = 6533,
    [267] = 7307,
    [666] = 6811,
}

-- How long one session may go without a catch before it ends. A gap this long
-- means the last outing is over and a new one started, so the counts begin
-- again from scratch; anything shorter keeps the same session going.
Data.SESSION_IDLE_SECONDS = 1800

-- The bonus an item id gives when used as a fishing pole.
function Data.PoleBonus(id)
    local value = Data.POLE_BONUS[id]
    if type(value) == "number" then
        return value
    end
    return nil
end

-- The bonus a lure item id gives, read straight from LURES.
function Data.LureBonus(id)
    for index = 1, #Data.LURES do
        local lure = Data.LURES[index]
        if lure.id == id then
            return lure.bonus
        end
    end
    return nil
end

-- The skill the tooltip reports: rank plus modifier, with pole and lure
-- pieces alongside when they add up to that total. Pieces are left out when
-- the parts do not add up, since the game's own number still stands alone.
function Data.EffectiveSkill(rank, modifier, poleID, lureID)
    if type(rank) ~= "number" or type(modifier) ~= "number" then
        return nil
    end
    if rank ~= rank or modifier ~= modifier then
        return nil
    end
    local total = rank + modifier
    local pole = Data.PoleBonus(poleID)
    local lure = 0
    if lureID ~= nil then
        lure = Data.LureBonus(lureID)
    end
    if type(pole) == "number" and type(lure) == "number"
        and rank + pole + lure == total
    then
        return total, pole, lure
    end
    return total, nil, nil
end

-- Spell ids of the Fishing spell by rank. A channel on one of these means a bobber is out.
Data.FISHING_SPELLS = {
    [7620] = true,
    [7731] = true,
    [7732] = true,
    [18248] = true,
    [18249] = true,
    [33095] = true,
    [51294] = true,
    [131474] = true,
}

-- Soft interact setting wanted only while a bobber is out: the client then picks the bobber as
-- the interact target, so the one key can loot it without mouse aim. Above the
-- player's own value at login the game can ask for an interact key.
Data.SOFT_TARGET = { SoftTargetInteract = "3" }
-- Volume levels applied so the splash sound does not fight other audio:
-- effects stay audible, music and ambience go silent.
Data.SPLASH = { Sound_SFXVolume = "1", Sound_MusicVolume = "0", Sound_AmbienceVolume = "0" }

-- The bobber's name in the English client. A soft interact target with any other name is not looted.
Data.BOBBER_NAME = "Fishing Bobber"
-- Two clicks close together count as one double click; past it they are two
-- separate clicks.
Data.DOUBLE_CLICK_WINDOW = 0.4

-- Saved defaults: every setting starts on. EnsureDB only fills values in
-- that are not booleans yet, so a choice the player already made stands.
Data.DEFAULT_SETTINGS = { oneKey = true, doubleClick = true, splash = true, showBar = true }

-- Return the saved database guaranteed usable: tables where tables belong,
-- version stamped, settings filled with defaults. Valid extra data survives:
-- nothing here drops keys it does not know. Optional tables (restore,
-- windowPoint, windowSize, catchesPoint, catchesSize) and sessions are kept
-- only when the save already carried them as tables; installed is kept only
-- when it is a number.
function Data.EnsureDB(raw)
    local db = type(raw) == "table" and raw or {}
    -- A save without a version is stamped now, so later migrations can tell
    -- old saves from current ones.
    if type(db.version) ~= "number" then
        db.version = 1
    end
    if type(db.settings) ~= "table" then
        db.settings = {}
    end
    for key, value in pairs(Data.DEFAULT_SETTINGS) do
        if type(value) == "boolean" and type(db.settings[key]) ~= "boolean" then
            db.settings[key] = value
        end
    end
    if type(db.characters) ~= "table" then
        db.characters = {}
    end
    if type(db.catches) ~= "table" then
        db.catches = {}
    end
    if type(db.restore) ~= "table" then
        db.restore = nil
    end
    if type(db.windowPoint) ~= "table" then
        db.windowPoint = nil
    end
    if type(db.windowSize) ~= "table" then
        db.windowSize = nil
    end
    if type(db.catchesPoint) ~= "table" then
        db.catchesPoint = nil
    end
    if type(db.catchesSize) ~= "table" then
        db.catchesSize = nil
    end
    if type(db.sessions) ~= "table" then
        db.sessions = {}
    end
    if type(db.installed) ~= "number" then
        db.installed = nil
    end
    return db
end

-- One decision for what the addon should do next, read from the state the
-- caller assembled: "none", "equip", "cast", "loot" or "wait". The rules run
-- in priority order: the addon must be on and out of combat before anything
-- happens; a worn pole either casts or collects the catch; a missing pole is
-- only worth equipping when one is actually carried.
function Data.NextAction(s)
    if s.settingOn ~= true then
        return "none"
    end
    if s.inCombat == true then
        return "none"
    end
    if s.poleWorn == true then
        if s.channeling == true then
            if s.bobberTargeted == false then
                return "wait"
            end
            return "loot"
        end
        return "cast"
    end
    if type(s.poleInBags) == "number" then
        return "equip"
    end
    return "none"
end

-- The best pole held: the first id in POLE_ORDER whose count is positive.
-- Counts map an item id to how many of it are carried; anything else finds
-- no pole.
function Data.FindPole(counts)
    if type(counts) ~= "table" then
        return nil
    end
    for index = 1, #Data.POLE_ORDER do
        local id = Data.POLE_ORDER[index]
        local count = counts[id]
        if type(count) == "number" and count > 0 then
            return id
        end
    end
    return nil
end

-- The best lure used, walking LURES from the top down. nameOf(itemID) gives
-- the cached item name; a lure is skipped when its name is unknown, because
-- the client may not have cached that tooltip yet. Returns the lure id, its
-- count and its name.
function Data.FindLure(counts, nameOf)
    if type(counts) ~= "table" or type(nameOf) ~= "function" then
        return nil
    end
    for index = 1, #Data.LURES do
        local lure = Data.LURES[index]
        local count = counts[lure.id]
        if type(count) == "number" and count > 0 then
            local name = nameOf(lure.id)
            if type(name) == "string" and name ~= "" then
                return lure.id, count, name
            end
        end
    end
    return nil
end

-- The item id inside an item link ("...item:19970:..."), as a number. Links
-- that carry no item id give no id back.
function Data.ItemIDFromLink(link)
    if type(link) ~= "string" then
        return nil
    end
    local digits = string.match(link, "item:(%d+)")
    if digits then
        return tonumber(digits)
    end
    return nil
end

-- Read a cvar through getCVar for each requested name and keep the values
-- that are strings: numbers and nil are skipped, so only real string values
-- reach the table.
function Data.SnapshotCVars(getCVar, names)
    local snapshot = {}
    if type(names) ~= "table" then
        return snapshot
    end
    for index = 1, #names do
        local name = names[index]
        local value = type(getCVar) == "function" and getCVar(name) or nil
        if type(value) == "string" then
            snapshot[name] = value
        end
    end
    return snapshot
end

-- Which cvars to set while fishing: none when the pole is not worn. With the
-- pole worn, splash on adds the volume entries, and the soft target entry is
-- added only while a bobber is out and one key is on. Each copy holds its own
-- values, so writing them never edits the constant tables.
function Data.DesiredCVars(settings, poleWorn, channeling)
    local desired = {}
    if poleWorn ~= true then
        return desired
    end
    if type(settings) ~= "table" then
        return desired
    end
    if settings.oneKey ~= false and channeling == true then
        for name, value in pairs(Data.SOFT_TARGET) do
            desired[name] = value
        end
    end
    if settings.splash ~= false then
        for name, value in pairs(Data.SPLASH) do
            desired[name] = value
        end
    end
    return desired
end

-- Items currently in the loot window, limited to fishing catches. Every api
-- function is checked before it is called, so a missing piece of the API
-- yields an empty list instead of an error.
function Data.ParseLoot(api)
    local items = {}
    if type(api) ~= "table" then
        return items
    end
    if type(api.IsFishingLoot) ~= "function" then
        return items
    end
    if api.IsFishingLoot() ~= true then
        return items
    end
    if type(api.GetNumLootItems) ~= "function" then
        return items
    end
    local slots = api.GetNumLootItems()
    if type(slots) ~= "number" then
        return items
    end
    for index = 1, slots do
        local hasItem = type(api.LootSlotHasItem) == "function"
            and api.LootSlotHasItem(index) == true
        local itemID = type(api.GetLootSlotLink) == "function"
            and Data.ItemIDFromLink(api.GetLootSlotLink(index))
            or nil
        if hasItem and type(itemID) == "number" then
            local count = 1
            if type(api.GetLootSlotInfo) == "function" then
                local _, _, infoCount = api.GetLootSlotInfo(index)
                if type(infoCount) == "number" and infoCount >= 1 then
                    count = infoCount
                end
            end
            items[#items + 1] = { itemID = itemID, count = count }
        end
    end
    return items
end

-- How a character record should be shown: name, plus surname when there is
-- one. Records without a usable name show as Unknown. Same rule as the rest
-- of Mehlo uses.
function Data.DisplayName(record)
    if type(record) ~= "table" or type(record.name) ~= "string" then
        return "Unknown"
    end
    if type(record.surname) == "string" and record.surname ~= "" then
        return record.name .. " " .. record.surname
    end
    return record.name
end

-- Money as text: the client formatter when it exists, otherwise gold, silver
-- and coins split out by hand. Zero or less, and amounts that are not
-- numbers, give no text. The fallback rounds copper first, since a fraction
-- of a coin cannot be spent.
function Data.MoneyText(copper)
    if type(copper) ~= "number" or copper <= 0 then
        return nil
    end
    if type(_G.GetMoneyString) == "function" then
        return _G.GetMoneyString(copper, true)
    end
    local coins = math.floor(copper + 0.5)
    if coins <= 0 then
        return nil
    end
    local gold = math.floor(coins / 10000)
    local silver = math.floor((coins % 10000) / 100)
    local cents = coins % 100
    local parts = {}
    if gold > 0 then
        parts[#parts + 1] = tostring(gold) .. "g"
    end
    if silver > 0 or (gold > 0 and cents > 0) then
        parts[#parts + 1] = tostring(silver) .. "s"
    end
    if cents > 0 then
        parts[#parts + 1] = tostring(cents) .. "c"
    end
    if #parts == 0 then
        return nil
    end
    return table.concat(parts, " ")
end

-- How long ago something was seen, in words: just now, minutes, hours or
-- days. Times that are not numbers give no text.
function Data.AgeText(now, seen)
    if type(now) ~= "number" or type(seen) ~= "number" then
        return nil
    end
    local age = now - seen
    if age < 0 then
        age = 0
    end
    if age < 60 then
        return "just now"
    end
    if age < 3600 then
        return math.floor(age / 60) .. "m ago"
    end
    if age < 86400 then
        return math.floor(age / 3600) .. "h ago"
    end
    return math.floor(age / 86400) .. "d ago"
end

ns.Data = Data