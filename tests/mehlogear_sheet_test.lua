local _ = ...

-- Sheet tests: the character sheet panel data built from a snapshot of
-- the player's stats, plus the talent tree summary lines.

local gearNs = {}
for _, name in ipairs({ "Data.lua", "Weights.lua", "Judge.lua", "Sheet.lua" }) do
    local chunk = loadfile("MehloGear/" .. name)
    assert(chunk, "cannot load MehloGear/" .. name)
    chunk("MehloGear", gearNs)
end
local Sheet, Gear = gearNs.Sheet, gearNs.Gear

local tests = {}

-- Helper to find an entry by key in a Rows result.
local function findByKey(rows, key)
    for _, entry in ipairs(rows) do
        if entry.key == key then
            return entry
        end
    end
    return nil
end

local function record(class, level, spec, talents)
    return { class = class, level = level, spec = spec, talents = talents }
end

-- BuildLine joins nonzero trees in points order, ties keep display order.
function tests.BuildLineSortsAndFormatsTrees(_, assert_eq)
    local r = record(nil, nil, nil,
        { { name = "Arms", points = 11 }, { name = "Fury", points = 0 }, { name = "Protection", points = 0 } })
    assert_eq(Sheet.BuildLine(r), "Arms 11 / Fury 0 / Protection 0",
        "build line orders by points")

    local r2 = record(nil, nil, nil,
        { { name = "Arms", points = 0 }, { name = "Fury", points = 21 }, { name = "Protection", points = 5 } })
    assert_eq(Sheet.BuildLine(r2), "Fury 21 / Protection 5 / Arms 0",
        "build line puts Fury first")

    local r3 = record(nil, nil, nil,
        { { name = "Arms", points = 5 }, { name = "Fury", points = 5 }, { name = "Protection", points = 0 } })
    assert_eq(Sheet.BuildLine(r3), "Arms 5 / Fury 5 / Protection 0",
        "tie keeps display order")

    local r4 = record(nil, nil, nil,
        { { name = "Arms", points = 0 }, { name = "Fury", points = 0 }, { name = "Protection", points = 0 } })
    assert_eq(Sheet.BuildLine(r4), "No talents yet",
        "all zero points says No talents yet")

    assert_eq(Sheet.BuildLine({}), nil, "empty record gives nil")
    assert_eq(Sheet.BuildLine(nil), nil, "nil record gives nil")
    assert_eq(Sheet.BuildLine({ talents = "nope" }), nil,
        "non-table talents give nil")
end

-- TreeName picks the tree with the most points.
function tests.TreeNamePicksTheTopTree(_, assert_eq)
    local r = record(nil, nil, 2,
        { { name = "Arms", points = 1 }, { name = "Fury", points = 9 }, { name = "Protection", points = 0 } })
    assert_eq(Sheet.TreeName(r), "Fury", "Fury has the most points")

    assert_eq(Sheet.TreeName(record(nil, nil, nil, r.talents)), nil,
        "nil spec gives nil")
    assert_eq(Sheet.TreeName(record(nil, nil, 2)), nil,
        "no talents gives nil")
end

-- PriorityLine text and owner flag per class, level and spec.
function tests.PriorityLineMatchesTheRuledRows(_, assert_eq)
    local text, owner

    text, owner = Sheet.PriorityLine(record("PRIEST", 60, 3))
    assert_eq(text, "Priority: Hit > Spell Power > Crit", "priest text")
    assert_eq(owner, nil, "priest is not owner ruled")

    text, owner = Sheet.PriorityLine(record("HUNTER", 30, 1))
    assert_eq(text, "Priority: Ranged damage per second = Agility", "hunter tie text")
    assert_eq(owner, nil, "hunter is not owner ruled")

    text, owner = Sheet.PriorityLine(record("PALADIN", 60, 3))
    assert_eq(text, "Priority: Hit > Expertise", "paladin shows Expertise as written")
    assert_eq(owner, nil, "paladin is not owner ruled")

    text, owner = Sheet.PriorityLine(record("ROGUE", 60, 1))
    assert_eq(text, "Priority (your ruling): Hit > Agility > Crit", "rogue text")
    assert_eq(owner, true, "rogue is owner ruled")

    text, owner = Sheet.PriorityLine(record("WARRIOR", 30, 1))
    assert_eq(text, "Priority (your ruling): Damage per second > Strength = Attack Power",
        "warrior leveling text")
    assert_eq(owner, true, "warrior leveling is owner ruled")

    text, owner = Sheet.PriorityLine(record("DRUID", 30, 2))
    assert_eq(text,
        "Priority (your ruling): Strength = Agility = Attack Power > Stamina = Intellect = Spirit",
        "druid tie text collapses duplicate names")
    assert_eq(owner, true, "druid is owner ruled")

    text, owner = Sheet.PriorityLine(record("WARRIOR", 60, 2,
        { { name = "Arms", points = 0 }, { name = "Fury", points = 31 }, { name = "Protection", points = 0 } }))
    assert_eq(text, "No agreed priority for Fury yet", "no agreement names the tree")
    assert_eq(owner, nil, "no agreement is not owner ruled")

    text, owner = Sheet.PriorityLine(record("WARRIOR", 60, 2))
    assert_eq(text, "No agreed priority for this tree yet",
        "no talents says this tree")
    assert_eq(owner, nil, "no talents is not owner ruled")

    text, owner = Sheet.PriorityLine(record("WARRIOR", 60, nil))
    assert_eq(text, nil, "nil spec gives nil text")
    assert_eq(owner, nil, "nil spec gives nil owner")

    text, owner = Sheet.PriorityLine(nil)
    assert_eq(text, nil, "nil record gives nil text")
    assert_eq(owner, nil, "nil record gives nil owner")
end

-- HighlightKeys maps a priority's stats onto panel keys.
function tests.HighlightKeysCoverThePriorityStats(_, assert_eq)
    local set = Sheet.HighlightKeys(record("PRIEST", 60, 3))
    assert_eq(set.SPELL_HIT, true, "SPELL_HIT highlighted")
    assert_eq(set.MELEE_HIT, true, "MELEE_HIT highlighted")
    assert_eq(set.RANGED_HIT, true, "RANGED_HIT highlighted")
    assert_eq(set.SPELL_DAMAGE, true, "SPELL_DAMAGE highlighted")
    assert_eq(set.SPELL_CRIT, true, "SPELL_CRIT highlighted")
    assert_eq(set.MELEE_CRIT, true, "MELEE_CRIT highlighted")
    assert_eq(set.RANGED_CRIT, true, "RANGED_CRIT highlighted")
    assert_eq(set.STRENGTH, nil, "STRENGTH not highlighted")

    set = Sheet.HighlightKeys(record("WARRIOR", 30, 1))
    assert_eq(set.STRENGTH, true, "STRENGTH highlighted")
    assert_eq(set.MELEE_AP, true, "MELEE_AP highlighted")

    set = Sheet.HighlightKeys(record("PALADIN", 60, 3))
    assert_eq(set.EXPERTISE, true, "EXPERTISE highlighted")

    set = Sheet.HighlightKeys(record("WARRIOR", 60, 2))
    assert_eq(next(set) == nil, true, "no agreement highlights nothing")
end

-- StatsFooter summarises the snapshot state in one line.
function tests.StatsFooterDescribesTheSnapshot(_, assert_eq)
    local dateFn = function(fmt, ts) return fmt .. "@" .. ts end

    assert_eq(Sheet.StatsFooter(nil, false, dateFn), "Log in to capture stats",
        "no snapshot while logged out")
    assert_eq(Sheet.StatsFooter(nil, true, dateFn), "Log in to capture stats",
        "no snapshot while logged in")

    assert_eq(Sheet.StatsFooter({ capturedAt = 100, rows = {} }, false, dateFn),
        "Stats as of %Y-%m-%d %H:%M@100", "captured snapshot shows the date")
    assert_eq(Sheet.StatsFooter({ capturedAt = 100, buffs = true, rows = {} }, false, dateFn),
        "Stats as of %Y-%m-%d %H:%M@100  * buffs active",
        "captured snapshot notes buffs")
    assert_eq(Sheet.StatsFooter({ capturedAt = 100, rows = {} }, true, dateFn),
        "Live stats", "live snapshot while logged in")
    assert_eq(Sheet.StatsFooter({ capturedAt = 100, buffs = true, rows = {} }, true, dateFn),
        "Live stats  * buffs active", "live snapshot notes buffs")
end

-- Rows for a warrior snapshot: grouped, ordered, highlighted.
function tests.RowsWarrior(_, assert_eq)
    local stats = { capturedAt = 1, rows = {
        STRENGTH = { value = 120, base = 100, pos = 20 },
        AGILITY = { value = 80 },
        MELEE_AP = { value = 300 },
        MELEE_CRIT = { value = 5.256 },
        MELEE_HIT = { value = 1 },
        DODGE = { value = 3.5 },
        BLOCK = { value = 0 },
        ARMOR = { value = 1500, base = 1200, pos = 300 },
        SPELL_CRIT = { value = 2 },
        RES_FIRE = { value = 10 },
    } }
    local rows = Sheet.Rows("WARRIOR", stats, {}, { STRENGTH = true })

    assert_eq(#rows, 12, "twelve entries")

    assert_eq(rows[1].kind, "header", "entry 1 is a header")
    assert_eq(rows[1].group, "BASE", "entry 1 is the BASE group")
    assert_eq(rows[1].title, "Base", "entry 1 title")
    assert_eq(rows[1].collapsed, false, "entry 1 not collapsed")

    local e = rows[2]
    assert_eq(e.kind, "stat", "entry 2 is a stat")
    assert_eq(e.key, "STRENGTH", "entry 2 key")
    assert_eq(e.label, "Strength", "entry 2 label")
    assert_eq(e.text, "120", "entry 2 text")
    assert_eq(e.highlight, true, "entry 2 highlighted")
    assert_eq(e.tint, "good", "entry 2 tinted good")

    e = rows[3]
    assert_eq(e.key, "AGILITY", "entry 3 key")
    assert_eq(e.text, "80", "entry 3 text")
    assert_eq(e.highlight, false, "entry 3 not highlighted")
    assert_eq(e.tint, nil, "entry 3 not tinted")

    e = rows[4]
    assert_eq(e.kind, "header", "entry 4 is a header")
    assert_eq(e.group, "MELEE", "entry 4 is the MELEE group")
    assert_eq(e.title, "Melee", "entry 4 title")

    e = rows[5]
    assert_eq(e.kind, "stat", "entry 5 is a stat")
    assert_eq(e.key, "MELEE_AP", "entry 5 key")
    assert_eq(e.label, "Attack power", "entry 5 label")
    assert_eq(e.text, "300", "entry 5 text")

    e = rows[6]
    assert_eq(e.key, "MELEE_CRIT", "entry 6 key")
    assert_eq(e.label, "Crit chance", "entry 6 label")
    assert_eq(e.text, "5.26%", "entry 6 text")

    e = rows[7]
    assert_eq(e.key, "MELEE_HIT", "entry 7 key")
    assert_eq(e.label, "Hit chance", "entry 7 label")
    assert_eq(e.text, "1.00%", "entry 7 text")

    e = rows[8]
    assert_eq(e.kind, "header", "entry 8 is a header")
    assert_eq(e.group, "DEFENSE", "entry 8 is the DEFENSE group")
    assert_eq(e.title, "Defense", "entry 8 title")

    e = rows[9]
    assert_eq(e.kind, "stat", "entry 9 is a stat")
    assert_eq(e.key, "ARMOR", "entry 9 key")
    assert_eq(e.label, "Armor", "entry 9 label")
    assert_eq(e.text, "1500", "entry 9 text")
    assert_eq(e.tint, "good", "entry 9 tinted good")

    e = rows[10]
    assert_eq(e.key, "DODGE", "entry 10 key")
    assert_eq(e.label, "Dodge", "entry 10 label")
    assert_eq(e.text, "3.50%", "entry 10 text")

    e = rows[11]
    assert_eq(e.kind, "header", "entry 11 is a header")
    assert_eq(e.group, "RESISTANCES", "entry 11 is the RESISTANCES group")
    assert_eq(e.title, "Resistances", "entry 11 title")

    e = rows[12]
    assert_eq(e.kind, "stat", "entry 12 is a stat")
    assert_eq(e.key, "RES_FIRE", "entry 12 key")
    assert_eq(e.label, "Fire", "entry 12 label")
    assert_eq(e.text, "10", "entry 12 text")

    assert_eq(findByKey(rows, "SPELL_CRIT"), nil,
        "SPELL_CRIT is not a warrior stat")
    assert_eq(findByKey(rows, "BLOCK"), nil,
        "zero block is hidden")
end

-- Rows with a collapsed group hides its stats.
function tests.RowsCollapsed(_, assert_eq)
    local stats = { capturedAt = 1, rows = {
        STRENGTH = { value = 120, base = 100, pos = 20 },
        AGILITY = { value = 80 },
        MELEE_AP = { value = 300 },
        MELEE_CRIT = { value = 5.256 },
        MELEE_HIT = { value = 1 },
        DODGE = { value = 3.5 },
        BLOCK = { value = 0 },
        ARMOR = { value = 1500, base = 1200, pos = 300 },
        SPELL_CRIT = { value = 2 },
        RES_FIRE = { value = 10 },
    } }
    local rows = Sheet.Rows("WARRIOR", stats, { MELEE = true }, { STRENGTH = true })

    assert_eq(#rows, 9, "nine entries with MELEE collapsed")
    assert_eq(rows[4].kind, "header", "entry 4 is a header")
    assert_eq(rows[4].group, "MELEE", "entry 4 is the MELEE group")
    assert_eq(rows[4].collapsed, true, "entry 4 is collapsed")
    assert_eq(rows[5].group, "DEFENSE", "entry 5 is the DEFENSE group")
end

-- Buffed stats get a marker except primary and attack power.
function tests.RowsBuffMarker(_, assert_eq)
    local stats = { capturedAt = 1, buffs = true, rows = {
        STRENGTH = { value = 120, base = 100, pos = 20 },
        AGILITY = { value = 80 },
        MELEE_AP = { value = 300 },
        MELEE_CRIT = { value = 5.256 },
        MELEE_HIT = { value = 1 },
        DODGE = { value = 3.5 },
        BLOCK = { value = 0 },
        ARMOR = { value = 1500, base = 1200, pos = 300 },
        SPELL_CRIT = { value = 2 },
        RES_FIRE = { value = 10 },
    } }
    local rows = Sheet.Rows("WARRIOR", stats, {}, { STRENGTH = true })

    assert_eq(findByKey(rows, "MELEE_CRIT").text, "5.26%*",
        "MELEE_CRIT carries the buff marker")
    assert_eq(findByKey(rows, "MELEE_HIT").text, "1.00%*",
        "MELEE_HIT carries the buff marker")
    assert_eq(findByKey(rows, "DODGE").text, "3.50%*",
        "DODGE carries the buff marker")
    assert_eq(findByKey(rows, "ARMOR").text, "1500*",
        "ARMOR carries the buff marker")
    assert_eq(findByKey(rows, "MELEE_AP").text, "300",
        "MELEE_AP has no marker")
    assert_eq(findByKey(rows, "STRENGTH").text, "120",
        "STRENGTH has no marker")
end

-- Rows without a snapshot is empty.
function tests.RowsNoSnapshot(_, assert_eq)
    local rows = Sheet.Rows("WARRIOR", nil, {}, {})
    assert_eq(#rows, 0, "no snapshot yields no rows")
end

-- Rows for a caster keeps only caster stats in group order.
function tests.RowsCaster(_, assert_eq)
    local rows = Sheet.Rows("MAGE", { capturedAt = 1, rows = {
        INTELLECT = { value = 200 },
        SPELL_DAMAGE = { value = 120 },
        SPELL_HEALING = { value = 120 },
        SPELL_CRIT = { value = 4 },
        MANA_REGEN = { value = 30 },
        MELEE_AP = { value = 10 },
        PARRY = { value = 5 },
    } }, {}, {})

    local keys = {}
    for _, entry in ipairs(rows) do
        if entry.kind == "stat" then
            keys[#keys + 1] = entry.key
        end
    end
    assert_eq(#keys, 5, "five caster stats")
    assert_eq(keys[1], "INTELLECT", "first stat is INTELLECT")
    assert_eq(keys[2], "SPELL_DAMAGE", "second stat is SPELL_DAMAGE")
    assert_eq(keys[3], "SPELL_HEALING", "third stat is SPELL_HEALING")
    assert_eq(keys[4], "SPELL_CRIT", "fourth stat is SPELL_CRIT")
    assert_eq(keys[5], "MANA_REGEN", "fifth stat is MANA_REGEN")
    assert_eq(findByKey(rows, "MELEE_AP"), nil,
        "MELEE_AP is not a mage stat")
    assert_eq(findByKey(rows, "PARRY"), nil,
        "PARRY is not a mage stat")
end

-- GROUPS mirrors the saved key list in Data.lua.
function tests.GroupsMatchTheSavedKeys(_, assert_eq)
    local keys = {}
    for _, group in ipairs(Sheet.GROUPS) do
        for _, key in ipairs(group.keys) do
            keys[#keys + 1] = key
        end
    end
    assert_eq(#keys, #Gear.STAT_KEYS, "same key count as STAT_KEYS")
    for i, key in ipairs(keys) do
        assert_eq(key, Gear.STAT_KEYS[i], "key " .. i .. " matches STAT_KEYS")
    end

    local ids = {}
    for _, group in ipairs(Sheet.GROUPS) do
        ids[#ids + 1] = group.id
    end
    assert_eq(ids[1], "BASE", "first group is BASE")
    assert_eq(ids[2], "MELEE", "second group is MELEE")
    assert_eq(ids[3], "RANGED", "third group is RANGED")
    assert_eq(ids[4], "SPELL", "fourth group is SPELL")
    assert_eq(ids[5], "DEFENSE", "fifth group is DEFENSE")
    assert_eq(ids[6], "RESISTANCES", "sixth group is RESISTANCES")
end

-- ContentHeight is header rows plus stat rows.
function tests.ContentHeight(_, assert_eq)
    assert_eq(Sheet.ROW_HEIGHT, 15, "row height")
    assert_eq(Sheet.HEADER_HEIGHT, 32, "header height")
    assert_eq(Sheet.ContentHeight({}), 0, "no rows is zero height")

    local stats = { capturedAt = 1, rows = {
        STRENGTH = { value = 120, base = 100, pos = 20 },
        AGILITY = { value = 80 },
        MELEE_AP = { value = 300 },
        MELEE_CRIT = { value = 5.256 },
        MELEE_HIT = { value = 1 },
        DODGE = { value = 3.5 },
        BLOCK = { value = 0 },
        ARMOR = { value = 1500, base = 1200, pos = 300 },
        SPELL_CRIT = { value = 2 },
        RES_FIRE = { value = 10 },
    } }
    local rows = Sheet.Rows("WARRIOR", stats, {}, { STRENGTH = true })
    assert_eq(Sheet.ContentHeight(rows), 4 * 32 + 8 * 15,
        "four headers and eight stats")
end

-- Header entries carry an arrow, stat entries carry a per-group stripe.
function tests.RowsHeaderArrowAndStripe(_, assert_eq)
    local stats = { capturedAt = 1, rows = {
        STRENGTH = { value = 120 },
        AGILITY = { value = 80 },
        STAMINA = { value = 90 },
        MELEE_AP = { value = 300 },
        MELEE_CRIT = { value = 5 },
        MELEE_HIT = { value = 1 },
        DODGE = { value = 3.5 },
    } }
    local rows = Sheet.Rows("WARRIOR", stats, {}, {})

    local base = rows[1]
    assert_eq(base.kind, "header", "entry 1 is the BASE header")
    assert_eq(base.arrow, "expanded", "the BASE header is expanded")

    assert_eq(rows[2].kind, "stat", "entry 2 is a stat")
    assert_eq(rows[2].stripe, false, "first BASE stat is not striped")
    assert_eq(rows[2].key, "STRENGTH", "first BASE stat is STRENGTH")
    assert_eq(rows[3].stripe, true, "second BASE stat is striped")
    assert_eq(rows[3].key, "AGILITY", "second BASE stat is AGILITY")
    assert_eq(rows[4].stripe, false, "third BASE stat is not striped")
    assert_eq(rows[4].key, "STAMINA", "third BASE stat is STAMINA")

    local meleeHeader, meleeStats, inMelee = nil, {}, false
    for _, entry in ipairs(rows) do
        if entry.kind == "header" then
            inMelee = entry.group == "MELEE"
            if inMelee then meleeHeader = entry end
        elseif inMelee then
            meleeStats[#meleeStats + 1] = entry
        end
    end
    assert_eq(meleeHeader ~= nil, true, "there is a MELEE header")
    assert_eq(#meleeStats, 3, "three melee stats")
    assert_eq(meleeStats[1].key, "MELEE_AP", "first melee stat is MELEE_AP")
    assert_eq(meleeStats[2].key, "MELEE_CRIT", "second melee stat is MELEE_CRIT")
    assert_eq(meleeStats[3].key, "MELEE_HIT", "third melee stat is MELEE_HIT")
    assert_eq(meleeStats[1].stripe, false, "first melee stat is not striped")
    assert_eq(meleeStats[2].stripe, true, "second melee stat is striped")
    assert_eq(meleeStats[3].stripe, false, "third melee stat is not striped")

    for _, entry in ipairs(rows) do
        if entry.kind == "stat" then
            assert_eq(type(entry.stripe), "boolean", entry.key .. " carries a boolean stripe")
        end
    end

    rows = Sheet.Rows("WARRIOR", stats, { BASE = true }, {})
    assert_eq(rows[1].group, "BASE", "entry 1 is the BASE group")
    assert_eq(rows[1].arrow, "collapsed", "the BASE header is collapsed")
    assert_eq(rows[4].group, "MELEE", "entry 4 is the MELEE group")
    assert_eq(rows[4].arrow, "expanded", "the MELEE header is still expanded")
end

-- Haste rows sit in group order, are class filtered and starred.
function tests.RowsHaste(_, assert_eq)
    local rows = Sheet.Rows("WARRIOR", { capturedAt = 1, rows = {
        MELEE_AP = { value = 300 },
        MELEE_CRIT = { value = 5 },
        MELEE_HASTE = { value = 15 },
        MELEE_HIT = { value = 1 },
    } }, {}, {})

    local keys = {}
    for _, entry in ipairs(rows) do
        if entry.kind == "stat" then
            keys[#keys + 1] = entry.key
        end
    end
    assert_eq(#keys, 4, "four melee stats")
    assert_eq(keys[1], "MELEE_AP", "first is MELEE_AP")
    assert_eq(keys[2], "MELEE_CRIT", "second is MELEE_CRIT")
    assert_eq(keys[3], "MELEE_HASTE", "third is MELEE_HASTE")
    assert_eq(keys[4], "MELEE_HIT", "fourth is MELEE_HIT")

    local haste = findByKey(rows, "MELEE_HASTE")
    assert_eq(haste.label, "Haste", "haste label")
    assert_eq(haste.text, "15.00%", "haste text")

    rows = Sheet.Rows("WARRIOR", { capturedAt = 1, buffs = true, rows = {
        MELEE_AP = { value = 300 },
        MELEE_CRIT = { value = 5 },
        MELEE_HASTE = { value = 15 },
        MELEE_HIT = { value = 1 },
    } }, {}, {})
    assert_eq(findByKey(rows, "MELEE_HASTE").text, "15.00%*",
        "buffed haste carries the marker")

    rows = Sheet.Rows("MAGE", { capturedAt = 1, rows = {
        SPELL_CRIT = { value = 2 },
        SPELL_HASTE = { value = 9.5 },
        SPELL_HIT = { value = 3 },
    } }, {}, {})
    keys = {}
    for _, entry in ipairs(rows) do
        if entry.kind == "stat" then
            keys[#keys + 1] = entry.key
        end
    end
    assert_eq(#keys, 3, "three spell stats")
    assert_eq(keys[1], "SPELL_CRIT", "first is SPELL_CRIT")
    assert_eq(keys[2], "SPELL_HASTE", "second is SPELL_HASTE")
    assert_eq(keys[3], "SPELL_HIT", "third is SPELL_HIT")
    haste = findByKey(rows, "SPELL_HASTE")
    assert_eq(haste.label, "Haste", "spell haste label")
    assert_eq(haste.text, "9.50%", "spell haste text")

    rows = Sheet.Rows("WARRIOR", { capturedAt = 1, rows = {
        MELEE_AP = { value = 300 },
        SPELL_HASTE = { value = 9.5 },
    } }, {}, {})
    assert_eq(findByKey(rows, "SPELL_HASTE"), nil,
        "SPELL_HASTE is not a warrior stat")

    rows = Sheet.Rows("MAGE", { capturedAt = 1, rows = {
        SPELL_CRIT = { value = 2 },
        MELEE_HASTE = { value = 15 },
    } }, {}, {})
    assert_eq(findByKey(rows, "MELEE_HASTE"), nil,
        "MELEE_HASTE is not a mage stat")

    rows = Sheet.Rows("WARRIOR", { capturedAt = 1, rows = {
        MELEE_AP = { value = 300 },
        MELEE_CRIT = { value = 5 },
        MELEE_HIT = { value = 1 },
    } }, {}, {})
    assert_eq(findByKey(rows, "MELEE_HASTE"), nil,
        "an old save without haste rows shows no haste")
end

-- A stale talent read (specLevel behind the level) silences the priority.
function tests.PriorityIsSilentWhenTheTalentReadIsStale(_, assert_eq)
    local stale = { class = "PRIEST", level = 60, spec = 3, specLevel = 40 }
    local text, owner = Sheet.PriorityLine(stale)
    assert_eq(text, nil, "stale spec gives nil text")
    assert_eq(owner, nil, "stale spec gives nil owner")
    assert_eq(next(Sheet.HighlightKeys(stale)) == nil, true,
        "stale spec highlights nothing")

    local fresh = { class = "PRIEST", level = 60, spec = 3, specLevel = 60 }
    text, owner = Sheet.PriorityLine(fresh)
    assert_eq(text, "Priority: Hit > Spell Power > Crit",
        "current spec shows the line")
    assert_eq(owner, nil, "priest is not owner ruled")
    local set = Sheet.HighlightKeys(fresh)
    assert_eq(set.SPELL_HIT, true, "SPELL_HIT highlighted")

    local noLevel = { class = "PRIEST", level = 60, spec = 3 }
    text = Sheet.PriorityLine(noLevel)
    assert_eq(text, "Priority: Hit > Spell Power > Crit",
        "no specLevel still shows the line")
end

-- Tint follows the net modifier: pos + neg.
function tests.TintFollowsTheNetModifier(_, assert_eq)
    local rows = Sheet.Rows("WARRIOR", { capturedAt = 1, rows = {
        STRENGTH = { value = 100, pos = 20, neg = -30 },
        AGILITY = { value = 100, pos = 30, neg = -20 },
        STAMINA = { value = 100, pos = 10, neg = -10 },
    } }, {}, {})

    assert_eq(findByKey(rows, "STRENGTH").tint, "bad",
        "net -10 is tinted bad")
    assert_eq(findByKey(rows, "AGILITY").tint, "good",
        "net +10 is tinted good")
    assert_eq(findByKey(rows, "STAMINA").tint, nil,
        "net 0 is not tinted")

    rows = Sheet.Rows("WARRIOR", { capturedAt = 1, rows = {
        INTELLECT = { value = 100, pos = 5 },
        SPIRIT = { value = 100, neg = -5 },
    } }, {}, {})

    assert_eq(findByKey(rows, "INTELLECT").tint, "good",
        "only pos is tinted good")
    assert_eq(findByKey(rows, "SPIRIT").tint, "bad",
        "only neg is tinted bad")
end

return tests
