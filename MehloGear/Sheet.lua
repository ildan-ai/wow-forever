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
    ITEM_MOD_HASTE_RATING_SHORT = { "MELEE_HASTE", "SPELL_HASTE" },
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

-- Lowers a name and strips everything that is not a letter or digit so a
-- short build key can match a full tree name without exact spelling.
local function normalizeName(text)
    if type(text) ~= "string" then
        return ""
    end
    local out = string.gsub(string.lower(text), "[^%w]", "")
    return out
end

-- Read-only lookup of the rotation build key the player picked in Mehlo
-- Skills for this character, so the sheet can follow it without editing it.
function Sheet.OverrideBuild(db, guid)
    if type(db) ~= "table" then
        return nil
    end
    if type(db.characters) ~= "table" then
        return nil
    end
    if guid == nil then
        return nil
    end
    local character = db.characters[guid]
    if type(character) ~= "table" then
        return nil
    end
    local key = character.rotationBuild
    if type(key) == "string" and #key >= 1 and #key <= 32 and key ~= "auto" then
        return key
    end
    return nil
end

-- Resolves a build key to the talent tree it names, accepting a prefix so
-- short keys like "feral" or "beastmastery" still point at the right tree.
function Sheet.OverrideTree(record, key)
    if type(record) ~= "table" or type(record.talents) ~= "table" then
        return nil
    end
    local wanted = normalizeName(key)
    if wanted == "" then
        return nil
    end
    for index, tree in ipairs(record.talents) do
        if type(tree) == "table" and type(tree.name) == "string" then
            local have = normalizeName(tree.name)
            if have == wanted or string.sub(have, 1, #wanted) == wanted then
                return index, tree.name
            end
        end
    end
    return nil
end

-- Builds the suffix line that says which build the sheet is showing, falling
-- back to the raw key when no tree matches it.
function Sheet.BuildSuffix(record, key)
    if type(key) ~= "string" or key == "" then
        return nil
    end
    local _, name = Sheet.OverrideTree(record, key)
    if name == nil then
        name = key
    end
    return "Showing the " .. name .. " build"
end

-- The sheet asks Mehlo Skills for the sourced sequence through a global it
-- looks up at render time, so the two addons never depend on each other; the
-- view says whether to show a line, a hint, or nothing.  The result may
-- also carry a pull list; the view turns it into a Pull line, and an
-- absent or malformed list just means no Pull line.
function Sheet.SequenceView(record, env)
    local hint = "Enable Mehlo Skills for pull and sequence"
    if type(env) ~= "table" or type(env.fn) ~= "function" then
        return { state = "absent", hint = hint }
    end
    if type(record) ~= "table" or type(record.class) ~= "string" then
        return { state = "hidden" }
    end
    local tree = nil
    local stale = type(record.specLevel) == "number"
        and type(record.level) == "number"
        and record.specLevel < record.level
    if not stale and type(record.spec) == "number" and type(record.talents) == "table" then
        local entry = record.talents[record.spec]
        if type(entry) == "table" and type(entry.name) == "string" and entry.name ~= "" then
            tree = entry.name
        end
    end
    local query = { class = record.class, tree = tree, level = record.level, build = env.buildKey }
    local ok, result = pcall(env.fn, query)
    if not ok or type(result) ~= "table" or result.schema ~= 1
        or type(result.single) ~= "table" then
        return { state = "hidden" }
    end
    local parts = {}
    local shown = 0
    local more = false
    for _, step in ipairs(result.single) do
        if type(step) ~= "table" or type(step.name) ~= "string" or step.name == "" then
            -- skip
        elseif shown >= 5 then
            more = true
            break
        else
            shown = shown + 1
            local text = tostring(shown) .. " " .. step.name
            if type(step.note) == "string" and step.note ~= "" then
                text = text .. " (" .. step.note .. ")"
            end
            parts[#parts + 1] = text
        end
    end
    if shown == 0 then
        return { state = "hidden" }
    end
    if more then
        parts[#parts + 1] = "..."
    end
    local pullLine = nil
    if type(result.pull) == "table" then
        local names = {}
        local morePull = false
        for _, step in ipairs(result.pull) do
            if type(step) == "table" and type(step.name) == "string" and step.name ~= "" then
                if #names >= 3 then
                    morePull = true
                    break
                end
                names[#names + 1] = step.name
            end
        end
        if #names > 0 then
            pullLine = "Pull: " .. table.concat(names, ", ")
            if morePull then
                pullLine = pullLine .. ", ..."
            end
        end
    end
    local label = "Sequence: "
    if result.basics == true then
        label = "Sequence (basics): "
    end
    local note = nil
    if result.checked ~= true then
        note = "not yet checked in game"
    end
    return { state = "ok", line = label .. table.concat(parts, "  "), note = note, pullLine = pullLine }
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

-- The tree the verdicts would use: a talent read taken at a lower level than
-- the character has now (a failed re-read after a level up) is stale, and the
-- sheet stays silent about priority rather than describe the wrong tree.
local function activeSpec(record)
    if type(record.spec) ~= "number" then
        return nil
    end
    if type(record.specLevel) == "number" and type(record.level) == "number"
        and record.specLevel < record.level then
        return nil
    end
    return record.spec
end

-- The agreed priority as one readable line, and whether the owner (not three
-- publishers) ruled it.  Tied stats collapse into one "a = b" entry, with
-- duplicate names dropped so aliases like feral attack power do not repeat.
function Sheet.PriorityLine(record, buildKey)
    if type(record) ~= "table" or type(record.class) ~= "string" then
        return nil, nil
    end
    local spec = activeSpec(record)
    if not spec then
        return nil, nil
    end
    local treeName
    if type(buildKey) == "string" and buildKey ~= "" then
        local index, name = Sheet.OverrideTree(record, buildKey)
        if index == nil then
            return "No agreed priority for that build yet", nil
        end
        spec = index
        treeName = name
    else
        treeName = Sheet.TreeName(record) or "this tree"
    end
    local W = Gear.Weights
    local row = W.Row(record.class, spec, record.level)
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
function Sheet.HighlightKeys(record, buildKey)
    local set = {}
    if type(record) ~= "table" or type(record.class) ~= "string" then
        return set
    end
    local spec = activeSpec(record)
    if not spec then
        return set
    end
    if type(buildKey) == "string" and buildKey ~= "" then
        local index = Sheet.OverrideTree(record, buildKey)
        if index == nil then
            return set
        end
        spec = index
    end
    local W = Gear.Weights
    local row = W.Row(record.class, spec, record.level)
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

-- Layout metrics for the panel rows: every stat line is one row high and
-- every group header a little taller.
Sheet.ROW_HEIGHT = 15
Sheet.HEADER_HEIGHT = 32

-- The stat rows grouped the way the panel shows them, top to bottom.
Sheet.GROUPS = {
    { id = "BASE", title = "Base", keys = {
        "STRENGTH", "AGILITY", "STAMINA", "INTELLECT", "SPIRIT" } },
    { id = "MELEE", title = "Melee", keys = {
        "MELEE_AP", "MELEE_CRIT", "MELEE_HASTE", "MELEE_HIT", "EXPERTISE" } },
    { id = "RANGED", title = "Ranged", keys = {
        "RANGED_AP", "RANGED_CRIT", "RANGED_HIT" } },
    { id = "SPELL", title = "Spell", keys = {
        "SPELL_DAMAGE", "SPELL_HEALING", "SPELL_CRIT", "SPELL_HASTE",
        "SPELL_HIT", "MANA_REGEN" } },
    { id = "DEFENSE", title = "Defense", keys = {
        "ARMOR", "DEFENSE", "DODGE", "PARRY", "BLOCK" } },
    { id = "RESISTANCES", title = "Resistances", keys = {
        "RES_HOLY", "RES_FIRE", "RES_NATURE", "RES_FROST", "RES_SHADOW",
        "RES_ARCANE" } },
}

-- The display label for each stat row.
local LABELS = {
    STRENGTH = "Strength",
    AGILITY = "Agility",
    STAMINA = "Stamina",
    INTELLECT = "Intellect",
    SPIRIT = "Spirit",
    MELEE_AP = "Attack power",
    MELEE_CRIT = "Crit chance",
    MELEE_HASTE = "Haste",
    MELEE_HIT = "Hit chance",
    EXPERTISE = "Expertise",
    RANGED_AP = "Attack power",
    RANGED_CRIT = "Crit chance",
    RANGED_HIT = "Hit chance",
    SPELL_DAMAGE = "Bonus damage",
    SPELL_HEALING = "Bonus healing",
    SPELL_CRIT = "Crit chance",
    SPELL_HASTE = "Haste",
    SPELL_HIT = "Hit chance",
    MANA_REGEN = "Mana per 5 sec",
    ARMOR = "Armor",
    DEFENSE = "Defense",
    DODGE = "Dodge",
    PARRY = "Parry",
    BLOCK = "Block",
    RES_HOLY = "Holy",
    RES_FIRE = "Fire",
    RES_NATURE = "Nature",
    RES_FROST = "Frost",
    RES_SHADOW = "Shadow",
    RES_ARCANE = "Arcane",
}

-- Turns a list of class names into a membership set.
local function set(list)
    local s = {}
    for _, v in ipairs(list) do
        s[v] = true
    end
    return s
end

-- Which classes see which rows; a key absent from CLASS_ROWS shows for
-- every class.
local MELEE_CLASSES = set({ "WARRIOR", "ROGUE", "HUNTER", "PALADIN",
    "SHAMAN", "DRUID" })
local RANGED_CLASSES = set({ "WARRIOR", "ROGUE", "HUNTER" })
local CASTER_CLASSES = set({ "MAGE", "PRIEST", "WARLOCK", "PALADIN",
    "SHAMAN", "DRUID" })
local MANA_CLASSES = set({ "HUNTER", "PALADIN", "SHAMAN", "DRUID",
    "MAGE", "PRIEST", "WARLOCK" })
local PARRY_CLASSES = set({ "WARRIOR", "ROGUE", "HUNTER", "PALADIN",
    "SHAMAN" })
local BLOCK_CLASSES = set({ "WARRIOR", "PALADIN", "SHAMAN" })

local CLASS_ROWS = {
    MELEE_AP = MELEE_CLASSES,
    MELEE_CRIT = MELEE_CLASSES,
    MELEE_HASTE = MELEE_CLASSES,
    MELEE_HIT = MELEE_CLASSES,
    EXPERTISE = MELEE_CLASSES,
    RANGED_AP = RANGED_CLASSES,
    RANGED_CRIT = RANGED_CLASSES,
    RANGED_HIT = RANGED_CLASSES,
    SPELL_DAMAGE = CASTER_CLASSES,
    SPELL_HEALING = CASTER_CLASSES,
    SPELL_CRIT = CASTER_CLASSES,
    SPELL_HASTE = CASTER_CLASSES,
    SPELL_HIT = CASTER_CLASSES,
    MANA_REGEN = MANA_CLASSES,
    PARRY = PARRY_CLASSES,
    BLOCK = BLOCK_CLASSES,
}

-- Keys shown as percentages.
local PERCENT_KEYS = set({ "MELEE_CRIT", "MELEE_HASTE", "MELEE_HIT",
    "RANGED_CRIT", "RANGED_HIT", "SPELL_CRIT", "SPELL_HASTE", "SPELL_HIT",
    "DODGE", "PARRY", "BLOCK" })

-- Keys that only exist in their buffed form, so a buffed capture marks
-- them rather than claiming the value is unbuffed.
local MARKER_KEYS = set({ "MELEE_CRIT", "MELEE_HASTE", "MELEE_HIT",
    "RANGED_CRIT", "RANGED_HIT", "SPELL_CRIT", "SPELL_HASTE", "SPELL_HIT",
    "DODGE", "PARRY", "BLOCK" })

-- Formats one stat value, adding the buff marker where the row only has
-- a buffed reading to show.
local function rowText(key, row, buffs)
    local text
    if PERCENT_KEYS[key] then
        text = string.format("%.2f%%", row.value)
    else
        text = string.format("%d", math.floor(row.value + 0.5))
    end
    if buffs == true then
        if MARKER_KEYS[key] then
            text = text .. "*"
        elseif key == "ARMOR" and type(row.pos) == "number" and row.pos > 0 then
            text = text .. "*"
        end
    end
    return text
end

-- The panel rows for one snapshot: group headers and their stat lines,
-- skipping rows that do not apply to the class or carry no value.
function Sheet.Rows(class, stats, collapsed, highlight)
    if type(stats) ~= "table" or type(stats.rows) ~= "table" then
        return {}
    end
    if type(collapsed) ~= "table" then
        collapsed = {}
    end
    if type(highlight) ~= "table" then
        highlight = {}
    end
    local out = {}
    for _, group in ipairs(Sheet.GROUPS) do
        local visible = {}
        for _, key in ipairs(group.keys) do
            local classes = CLASS_ROWS[key]
            if classes == nil or classes[class] then
                local row = stats.rows[key]
                if type(row) == "table" and type(row.value) == "number"
                    and not (key == "BLOCK" and row.value == 0) then
                    visible[#visible + 1] = key
                end
            end
        end
        if #visible > 0 then
            out[#out + 1] = {
                kind = "header",
                group = group.id,
                title = group.title,
                collapsed = collapsed[group.id] == true,
                arrow = collapsed[group.id] == true and "collapsed" or "expanded",
            }
            if collapsed[group.id] ~= true then
                local stripeCount = 0
                for _, key in ipairs(visible) do
                    stripeCount = stripeCount + 1
                    local row = stats.rows[key]
                    local net = (type(row.pos) == "number" and row.pos or 0)
                        + (type(row.neg) == "number" and row.neg or 0)
                    local tint
                    if net > 0 then
                        tint = "good"
                    elseif net < 0 then
                        tint = "bad"
                    end
                    out[#out + 1] = {
                        kind = "stat",
                        key = key,
                        label = LABELS[key],
                        text = rowText(key, row, stats.buffs),
                        highlight = highlight[key] == true,
                        tint = tint,
                        stripe = stripeCount % 2 == 0,
                    }
                end
            end
        end
    end
    return out
end

-- The total panel height for a row list: headers are taller than stat rows.
function Sheet.ContentHeight(rows)
    local total = 0
    for _, entry in ipairs(rows) do
        if entry.kind == "header" then
            total = total + Sheet.HEADER_HEIGHT
        else
            total = total + Sheet.ROW_HEIGHT
        end
    end
    return total
end
