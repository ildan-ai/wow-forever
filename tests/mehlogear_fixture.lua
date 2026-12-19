-- Fixture for the MehloGear Weights and Judge tests.  Every call returns
-- fresh tables so tests never leak state.

local F = {}

F.strings = {
    ITEM_SPELL_TRIGGER_ONEQUIP = "Equip:",
    ITEM_SPELL_TRIGGER_ONUSE = "Use:",
    ITEM_SPELL_TRIGGER_ONPROC = "Chance on hit:",
    -- The client's own values: tooltips print SPEED, while WEAPON_SPEED is
    -- the character sheet's label.
    SPEED = "Speed",
    WEAPON_SPEED = "Attack Speed",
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
    ITEM_MOD_STRENGTH = "%c%s Strength",
    ITEM_MOD_AGILITY = "%c%s Agility",
    ITEM_MOD_STAMINA = "%c%s Stamina",
    ITEM_MOD_INTELLECT = "%c%s Intellect",
    ITEM_MOD_SPIRIT = "%c%s Spirit",
}

-- Frozen weight templates: these are frozen mechanics rows for tests only;
-- the shipped rows live in Weights.lua.  Copied verbatim from
-- MehloGear/Weights.lua so tests keep exercising the judge mechanics when
-- Weights.lua stops carrying shared templates.

local function copy(row)
    local r = {}
    for key, value in pairs(row) do
        r[key] = value
    end
    return r
end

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

-- Mirrors the class compositions of Weights.CLASSES (without verified and
-- dualWield), so tests see exactly the rows Weights.lua ships today.
F.LEGACY = {
    WARRIOR = {
        [1] = copy(STR_MELEE),
        [2] = copy(STR_MELEE),
        [3] = copy(TANK),
        default = defaultRow(STR_MELEE),
    },
    PALADIN = {
        [1] = copy(HEALER),
        [2] = copy(TANK),
        [3] = copy(STR_MELEE),
        default = defaultRow(STR_MELEE),
    },
    HUNTER = {
        [1] = copy(HUNTER_RANGED),
        [2] = copy(HUNTER_RANGED),
        [3] = copy(HUNTER_RANGED),
        default = defaultRow(HUNTER_RANGED),
    },
    ROGUE = {
        [1] = copy(AGI_MELEE),
        [2] = copy(AGI_MELEE),
        [3] = copy(AGI_MELEE),
        default = defaultRow(AGI_MELEE),
    },
    PRIEST = {
        [1] = copy(HEALER),
        [2] = copy(HEALER),
        [3] = copy(CASTER),
        default = defaultRow(HEALER),
    },
    SHAMAN = {
        [1] = copy(CASTER),
        [2] = copy(STR_MELEE),
        [3] = copy(HEALER),
        default = defaultRow(STR_MELEE),
    },
    MAGE = {
        [1] = copy(CASTER),
        [2] = copy(CASTER),
        [3] = copy(CASTER),
        default = defaultRow(CASTER),
    },
    WARLOCK = {
        [1] = copy(CASTER),
        [2] = copy(CASTER),
        [3] = copy(CASTER),
        default = defaultRow(CASTER),
    },
    DRUID = {
        [1] = copy(CASTER),
        [2] = copy(FERAL),
        [3] = copy(HEALER),
        default = defaultRow(FERAL),
    },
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
                            local text = (fmt:gsub("%%c", "+"):gsub("%%d", tostring(value)):gsub("%%s", tostring(value)))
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

-- Runs fn inside pcall with verified set to false for the given class(es).
-- Shipped classes are all switched on, so a test of the silent path
-- switches one off for its own duration.
-- Does not touch Gear.Weights.Row.
function F.withUnverified(Gear, classes, fn)
    if type(classes) == "string" then
        classes = { classes }
    end
    local saved = {}
    for i = 1, #classes do
        local token = classes[i]
        local entry = Gear.Weights.CLASSES[token]
        if entry then
            saved[token] = entry.verified
            entry.verified = false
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

-- Runs fn inside pcall with verified set to true for the given class(es)
-- and Gear.Weights.Row pointing at F.LEGACY, then restores the previous
-- values.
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
    local originalRow = Gear.Weights.Row
    Gear.Weights.Row = function(class, spec, level)
        local entry = F.LEGACY[class]
        if entry == nil then
            return nil
        end
        if type(spec) == "number" and spec >= 1 and spec <= 3 and entry[spec] ~= nil then
            return entry[spec]
        end
        return entry.default
    end
    local results = { pcall(fn) }
    local ok = results[1]
    Gear.Weights.Row = originalRow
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