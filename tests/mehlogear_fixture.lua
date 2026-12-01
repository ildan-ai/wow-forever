-- Fixture for the MehloGear Weights and Judge tests.  Every call returns
-- fresh tables so tests never leak state.

local F = {}

F.strings = {
    ITEM_SPELL_TRIGGER_ONEQUIP = "Equip:",
    ITEM_SPELL_TRIGGER_ONUSE = "Use:",
    ITEM_SPELL_TRIGGER_ONPROC = "Chance on hit:",
    WEAPON_SPEED = "Speed",
    ITEM_CLASSES_ALLOWED = "Classes: %s",
    ITEM_RACES_ALLOWED = "Races: %s",
    ITEM_MIN_LEVEL = "Requires Level %d",
    LOCALIZED_CLASS_NAMES_MALE = {
        WARRIOR = "Warrior",
        PALADIN = "Paladin",
        HUNTER = "Hunter",
        ROGUE = "Rogue",
        PRIEST = "Priest",
        SHAMAN = "Shaman",
        MAGE = "Mage",
        WARLOCK = "Warlock",
        DRUID = "Druid",
    },
    ITEM_MOD_STRENGTH = "%c%d Strength",
    ITEM_MOD_AGILITY = "%c%d Agility",
    ITEM_MOD_STAMINA = "%c%d Stamina",
    ITEM_MOD_INTELLECT = "%c%d Intellect",
    ITEM_MOD_SPIRIT = "%c%d Spirit",
}

-- The last ns loaded by F.load().  Used by F.api to access
-- Gear.Weights.NO_LINE_KEYS and Gear.Weights.EQUIP_FORMATS.
local gearWeights = nil

-- Loads Data.lua, Weights.lua and Judge.lua in that order into a fresh
-- namespace and returns it.
function F.load()
    local ns = {}
    local files = { "Data.lua", "Weights.lua", "Judge.lua" }
    for i = 1, #files do
        local chunk = loadfile("MehloGear/" .. files[i])
        assert(chunk, "cannot load MehloGear/" .. files[i])
        chunk("MehloGear", ns)
    end
    assert(type(ns.Gear) == "table", "MehloGear did not define ns.Gear")
    gearWeights = ns.Gear.Weights
    return ns
end

-- Builds an api table for Gear.Judge.
-- items maps a link string to an item spec, opts controls api behaviour.
function F.api(items, opts)
    items = items or {}
    opts = opts or {}
    local api = {}

    api.UnitGUID = function()
        return opts.guid or "guid-me"
    end

    api.GetItemStats = function(link)
        local spec = items[link]
        if spec == nil then
            return nil
        end
        if spec.stats == nil then
            return nil
        end
        local copy = {}
        for key, value in pairs(spec.stats) do
            copy[key] = value
        end
        return copy
    end

    api.GetItemInfo = function(link)
        local spec = items[link]
        if spec == nil then
            return nil
        end
        if spec.noInfo then
            return nil
        end
        local setID = spec.set
        return "Name", link, 1, 20, 1, "Armor", "Cloth", 1, "INVTYPE_CHEST",
            0, 0, 4, 1, 0, 0, setID
    end

    api.GetItemSpell = function(link)
        local spec = items[link]
        if spec == nil then
            return nil
        end
        return spec.spell, spec.spell and 1234 or nil
    end

    api.GetTooltipLines = function(link)
        local spec = items[link]
        if spec == nil then
            return nil
        end
        if opts.noLines then
            return nil
        end
        if spec.lines ~= nil then
            return spec.lines
        end
        local ws = gearWeights
        local noLineKeys = ws and ws.NO_LINE_KEYS or {}
        local equipFormats = ws and ws.EQUIP_FORMATS or {}
        local lines = {}
        lines[#lines + 1] = { left = "Name" }
        local stats = spec.stats
        if stats then
            local keys = {}
            for key in pairs(stats) do
                keys[#keys + 1] = key
            end
            table.sort(keys)
            for i = 1, #keys do
                local key = keys[i]
                local value = stats[key]
                if not noLineKeys[key] then
                    local statName = key:match("^ITEM_MOD_(.+)_SHORT$")
                    if statName then
                        local fmt = F.strings["ITEM_MOD_" .. statName]
                        if fmt then
                            local text = fmt:gsub("%%c", "+"):gsub("%%d", tostring(value))
                            lines[#lines + 1] = { left = text }
                        else
                            local found = false
                            for ei = 1, #equipFormats do
                                local ef = equipFormats[ei]
                                if ef.key == key then
                                    local text = "Equip: " .. ef.format:gsub("%%d", tostring(value))
                                    lines[#lines + 1] = { left = text }
                                    found = true
                                    break
                                end
                            end
                            if not found then
                                -- key with neither format: no line
                            end
                        end
                    elseif key:find("^RESISTANCE") == 1 then
                        -- Resistances are in NO_LINE_KEYS, so we never reach here.
                    else
                        local found = false
                        for ei = 1, #equipFormats do
                            local ef = equipFormats[ei]
                            if ef.key == key then
                                local text = "Equip: " .. ef.format:gsub("%%d", tostring(value))
                                lines[#lines + 1] = { left = text }
                                found = true
                                break
                            end
                        end
                    end
                end
            end
        end
        if spec.speed then
            lines[#lines + 1] = {
                left = "Sword",
                right = "Speed " .. string.format("%.2f", spec.speed),
            }
        end
        if spec.extra then
            for i = 1, #spec.extra do
                lines[#lines + 1] = { left = spec.extra[i] }
            end
        end
        if spec.red then
            for i = 1, #spec.red do
                lines[#lines + 1] = { left = spec.red[i], red = true }
            end
        end
        return lines
    end

    if opts.noStrings then
        api.strings = nil
    else
        api.strings = F.strings
    end

    if opts.noSpell then
        api.GetItemSpell = nil
    end
    if opts.noInfo then
        api.GetItemInfo = nil
    end

    return api
end

-- Builds a character record.
function F.record(class, level, slots, extra)
    extra = extra or {}
    local r = {
        guid = "guid-me",
        name = "Tester",
        class = class,
        level = level,
        lastSeen = 1,
        slots = slots or {},
    }
    for key, value in pairs(extra) do
        r[key] = value
    end
    return r
end

-- Builds a slot entry.
function F.slot(itemID, link, equipLoc)
    return {
        itemID = itemID,
        link = link,
        itemLevel = 10,
        equipLoc = equipLoc,
    }
end

-- Runs fn inside pcall with verified set to true for the given class(es),
-- then restores the previous values.
function F.withVerified(Gear, classes, fn)
    if type(classes) == "string" then
        classes = { classes }
    end
    local saved = {}
    for i = 1, #classes do
        local token = classes[i]
        local entry = Gear.Weights.CLASSES[token]
        if entry then
            saved[token] = entry.verified
            entry.verified = true
        end
    end
    local results = { pcall(fn) }
    local ok = results[1]
    for i = 1, #classes do
        local token = classes[i]
        local entry = Gear.Weights.CLASSES[token]
        if entry and saved[token] ~= nil then
            entry.verified = saved[token]
        end
    end
    if not ok then
        error(results[2], 2)
    end
    return results[2]
end

-- Runs Gear.Judge with the record and api built from the arguments.
-- Verifies the class through F.withVerified before calling Judge.
function F.judge(Gear, class, level, wornSlots, itemsTable, item, apiOpts, recordExtra)
    local record = F.record(class, level, wornSlots, recordExtra)
    local api = F.api(itemsTable, apiOpts)
    return F.withVerified(Gear, class, function()
        return Gear.Judge(api, record, item)
    end)
end

return F