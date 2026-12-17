local _, ns = ...

local Gear = ns.Gear
local Sheet = {}
ns.Sheet = Sheet

-- The character sheet panel data.  Everything here is pure: the panel text
-- and highlight sets are computed from snapshots and records so the UI layer
-- stays free of stat and priority logic.

-- Maps an agreed stat key onto the panel stat keys it should light up, so
-- one agreed stat can highlight several panel rows (ratings apply to melee,
-- ranged and spell alike).
local PANEL_KEYS = {
    ITEM_MOD_STRENGTH_SHORT = { "STRENGTH" },
    ITEM_MOD_AGILITY_SHORT = { "AGILITY" },
    ITEM_MOD_STAMINA_SHORT = { "STAMINA" },
    ITEM_MOD_INTELLECT_SHORT = { "INTELLECT" },
    ITEM_MOD_SPIRIT_SHORT = { "SPIRIT" },
    ITEM_MOD_ATTACK_POWER_SHORT = { "MELEE_AP" },
    ITEM_MOD_FERAL_ATTACK_POWER_SHORT = { "MELEE_AP" },
    ITEM_MOD_RANGED_ATTACK_POWER_SHORT = { "RANGED_AP" },
    ITEM_MOD_SPELL_POWER_SHORT = { "SPELL_DAMAGE" },
    ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = { "SPELL_DAMAGE" },
    ITEM_MOD_SPELL_HEALING_DONE_SHORT = { "SPELL_HEALING" },
    ITEM_MOD_CRIT_RATING_SHORT = { "MELEE_CRIT", "RANGED_CRIT", "SPELL_CRIT" },
    ITEM_MOD_HIT_RATING_SHORT = { "MELEE_HIT", "RANGED_HIT", "SPELL_HIT" },
    ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = { "DEFENSE" },
    ITEM_MOD_DODGE_RATING_SHORT = { "DODGE" },
    ITEM_MOD_PARRY_RATING_SHORT = { "PARRY" },
    ITEM_MOD_BLOCK_RATING_SHORT = { "BLOCK" },
    ITEM_MOD_MANA_REGENERATION_SHORT = { "MANA_REGEN" },
    RESISTANCE0_NAME = { "ARMOR" },
    Expertise = { "EXPERTISE" },
}

-- The talent tree the character plays, named by the spec index into the
-- talent record; anything malformed means there is no tree name to show.
function Sheet.TreeName(record)
    if type(record) ~= "table" then
        return nil
    end
    if type(record.spec) ~= "number" then
        return nil
    end
    if type(record.talents) ~= "table" then
        return nil
    end
    local tree = record.talents[record.spec]
    if type(tree) ~= "table" then
        return nil
    end
    if type(tree.name) ~= "string" or tree.name == "" then
        return nil
    end
    return tree.name
end

-- One line naming every tree with its points, best tree first; ties keep
-- the display order so the line reads the same as the talent pane.  A
-- malformed entry hides the whole line rather than showing a partial one.
function Sheet.BuildLine(record)
    if type(record) ~= "table" then
        return nil
    end
    local talents = record.talents
    if type(talents) ~= "table" or talents[1] == nil then
        return nil
    end
    local entries = {}
    local allZero = true
    for i, tree in ipairs(talents) do
        if type(tree) ~= "table" or type(tree.name) ~= "string"
            or type(tree.points) ~= "number" then
            return nil
        end
        entries[i] = { name = tree.name, points = tree.points, index = i }
        if tree.points ~= 0 then
            allZero = false
        end
    end
    if allZero then
        return "No talents yet"
    end
    -- Comparing points first and breaking ties on the display index keeps
    -- the sort stable across table sorts in Lua.
    table.sort(entries, function(a, b)
        if a.points ~= b.points then
            return a.points > b.points
        end
        return a.index < b.index
    end)
    local parts = {}
    for i, entry in ipairs(entries) do
        parts[i] = entry.name .. " " .. entry.points
    end
    return table.concat(parts, " / ")
end

-- The display name for an agreed stat key: the weight table's own name when
-- it has one, else a name derived from the raw item mod key, else the key as
-- written (raw keys like "Expertise" read fine on their own).
local function statLabel(key)
    local name = Gear.Weights.StatName(key)
    if name ~= nil then
        return name
    end
    if type(key) == "string" and string.sub(key, 1, 10) == "ITEM_MOD_" then
        name = string.sub(key, 11)
        name = string.gsub(name, "_SHORT$", "")
        name = string.gsub(name, "_RATING", "")
        name = string.gsub(name, "_", " "):lower()
        name = string.upper(string.sub(name, 1, 1)) .. string.sub(name, 2)
        return name
    end
    return key
end

-- The agreed priority as one readable line, and whether the owner (not three
-- publishers) ruled it.  Tied stats collapse into one "a = b" entry, with
-- duplicate names dropped so aliases like feral attack power do not repeat.
function Sheet.PriorityLine(record)
    if type(record) ~= "table" or type(record.class) ~= "string"
        or type(record.spec) ~= "number" then
        return nil, nil
    end
    local treeName = Sheet.TreeName(record) or "this tree"
    local W = Gear.Weights
    local row = W.Row(record.class, record.spec, record.level)
    local ag = row and W.Agreement(row)
    if type(ag) ~= "table" or type(ag.top) ~= "table" or #ag.top == 0 then
        return "No agreed priority for " .. treeName .. " yet", nil
    end
    local parts = {}
    for i, entry in ipairs(ag.top) do
        local names
        if type(entry) == "table" then
            names = {}
            local seen = {}
            for _, key in ipairs(entry) do
                local label = statLabel(key)
                if not seen[label] then
                    seen[label] = true
                    names[#names + 1] = label
                end
            end
        else
            names = { statLabel(entry) }
        end
        parts[i] = table.concat(names, " = ")
    end
    local joined = table.concat(parts, " > ")
    if ag.owner == true then
        return "Priority (your ruling): " .. joined, true
    end
    return "Priority: " .. joined, nil
end

-- The panel stat keys the agreed priority should light up, empty when there
-- is no agreed priority to show; unknown stat keys add nothing.
function Sheet.HighlightKeys(record)
    local set = {}
    if type(record) ~= "table" or type(record.class) ~= "string"
        or type(record.spec) ~= "number" then
        return set
    end
    local W = Gear.Weights
    local row = W.Row(record.class, record.spec, record.level)
    local ag = row and W.Agreement(row)
    if type(ag) ~= "table" or type(ag.top) ~= "table" or #ag.top == 0 then
        return set
    end
    for _, entry in ipairs(ag.top) do
        local keys = type(entry) == "table" and entry or { entry }
        for _, key in ipairs(keys) do
            local panels = PANEL_KEYS[key]
            if type(panels) == "table" then
                for _, panelKey in ipairs(panels) do
                    set[panelKey] = true
                end
            end
        end
    end
    return set
end

-- The one-line snapshot summary under the panel.  A snapshot without a
-- capture time is as good as none, so it asks to log in again.
function Sheet.StatsFooter(stats, live, dateFn)
    if type(stats) ~= "table" then
        return "Log in to capture stats"
    end
    local suffix = stats.buffs == true and "  * buffs active" or ""
    if live == true then
        return "Live stats" .. suffix
    end
    if type(stats.capturedAt) ~= "number" then
        return "Log in to capture stats"
    end
    local formatDate = dateFn or date
    return "Stats as of " .. formatDate("%Y-%m-%d %H:%M", stats.capturedAt) .. suffix
end
