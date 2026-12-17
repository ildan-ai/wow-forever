local _ = ...

-- Saved-data tests for MehloGear/Data.lua: the character sheet's stat
-- keys, talent lists, stat snapshots and collapsed groups, all as they
-- come back out of the saved variables.

local gearNs = {}
local chunk = loadfile("MehloGear/Data.lua")
assert(chunk, "cannot load MehloGear/Data.lua")
chunk("MehloGear", gearNs)
local Gear = gearNs.Gear

local tests = {}

-- Helper: run a single record through EnsureDB and return it.
local function fix(record)
    return Gear.EnsureDB({ characters = { g = record } }).characters.g
end

-- STAT_KEYS lists every stat the sheet can show; STAT_GROUP_IDS names
-- the groups in display order.
function tests.StatKeysAndGroupIds(_, assert_eq)
    assert_eq(#Gear.STAT_KEYS, 28, "28 stat keys")
    assert_eq(Gear.STAT_KEYS[1], "STRENGTH", "first key is STRENGTH")
    assert_eq(Gear.STAT_KEYS[28], "RES_ARCANE", "last key is RES_ARCANE")
    assert_eq(Gear.STAT_KEYS[6], "MELEE_AP", "sixth key is MELEE_AP")

    local ids = {}
    for _, group in ipairs(Gear.STAT_GROUP_IDS) do
        ids[#ids + 1] = group
    end
    assert_eq(#ids, 6, "six group ids")
    assert_eq(ids[1], "BASE", "first group is BASE")
    assert_eq(ids[2], "MELEE", "second group is MELEE")
    assert_eq(ids[3], "RANGED", "third group is RANGED")
    assert_eq(ids[4], "SPELL", "fourth group is SPELL")
    assert_eq(ids[5], "DEFENSE", "fifth group is DEFENSE")
    assert_eq(ids[6], "RESISTANCES", "sixth group is RESISTANCES")
end

-- A well formed talent list survives the round trip, minus junk keys.
function tests.TalentsKept(_, assert_eq)
    local g = fix({
        name = "Sila",
        talents = {
            { name = "Arms", points = 11, junk = 1 },
            { name = "Fury", points = 0 },
            { name = "Protection", points = 0 },
        },
    })
    assert_eq(#g.talents, 3, "three entries kept")
    assert_eq(g.talents[1].name, "Arms", "first tree name")
    assert_eq(g.talents[1].points, 11, "first tree points")
    assert_eq(g.talents[1].junk, nil, "unknown fields dropped")
    assert_eq(g.talents[3].name, "Protection", "third tree name")
end

-- A record saved without talents stays without them.
function tests.TalentsMissingStaysMissing(_, assert_eq)
    local g = fix({ name = "Sila", spec = 2 })
    assert_eq(g.talents, nil, "no talents stays no talents")
    assert_eq(g.spec, 2, "spec kept")
end

-- Malformed talent lists are dropped wholesale, never half-kept.
function tests.TalentsMalformedDropped(_, assert_eq)
    local cases = {
        "x",
        {},
        {
            { name = "A", points = 1 },
            { name = "B", points = 0 },
            { name = "C", points = 0 },
            { name = "D", points = 0 },
        },
        { { name = "A", points = 1 }, { name = "B", points = -1 }, { name = "C", points = 0 } },
        { { name = "A", points = 1.5 }, { name = "B", points = 0 }, { name = "C", points = 0 } },
        { { name = 5, points = 1 }, { name = "B", points = 0 }, { name = "C", points = 0 } },
        { { name = "", points = 1 }, { name = "B", points = 0 }, { name = "C", points = 0 } },
        { { name = "A", points = 0 / 0 }, { name = "B", points = 0 }, { name = "C", points = 0 } },
        { { name = "A", points = 1 }, "x", { name = "C", points = 0 } },
    }
    for i, talents in ipairs(cases) do
        local g = fix({ name = "Sila", talents = talents })
        assert_eq(g.talents, nil, "malformed talents case " .. i .. " dropped")
    end
end

-- A valid snapshot survives: only known stat keys and numeric row
-- fields are kept.
function tests.StatsKept(_, assert_eq)
    local g = fix({
        name = "Sila",
        stats = {
            capturedAt = 100,
            buffs = true,
            rows = {
                STRENGTH = { value = 10, base = 8, pos = 2, neg = 0, junk = 1 },
                BOGUS = { value = 1 },
                AGILITY = { value = "x" },
                ARMOR = { value = 1 / 0 },
                DODGE = { value = 3.5 },
                MELEE_AP = "no",
            },
        },
    })
    local stats = g.stats
    assert_eq(stats.capturedAt, 100, "capturedAt kept")
    assert_eq(stats.buffs, true, "buffs kept")
    local rows = stats.rows
    assert_eq(rows.STRENGTH.value, 10, "STRENGTH value kept")
    assert_eq(rows.STRENGTH.base, 8, "STRENGTH base kept")
    assert_eq(rows.STRENGTH.pos, 2, "STRENGTH pos kept")
    assert_eq(rows.STRENGTH.neg, 0, "STRENGTH neg kept")
    assert_eq(rows.STRENGTH.junk, nil, "unknown row fields dropped")
    assert_eq(rows.BOGUS, nil, "unknown stat key dropped")
    assert_eq(rows.AGILITY, nil, "non-numeric value dropped")
    assert_eq(rows.ARMOR, nil, "infinite value dropped")
    assert_eq(rows.DODGE.value, 3.5, "fractional value kept")
    assert_eq(rows.DODGE.base, nil, "absent base stays absent")
    assert_eq(rows.MELEE_AP, nil, "non-table row dropped")
end

-- The buffs flag is only ever true: any other value means no flag.
function tests.StatsBuffsOnlyTrue(_, assert_eq)
    local g = fix({
        name = "Sila",
        stats = { capturedAt = 5, buffs = "yes", rows = { DODGE = { value = 1 } } },
    })
    assert_eq(g.stats.buffs, nil, "string buffs dropped")

    g = fix({
        name = "Sila",
        stats = { capturedAt = 5, buffs = false, rows = { DODGE = { value = 1 } } },
    })
    assert_eq(g.stats.buffs, nil, "false buffs dropped")
end

-- Unusable snapshots are dropped whole, not repaired in place.
function tests.StatsUnusableDropped(_, assert_eq)
    local cases = {
        "x",
        { capturedAt = 0, rows = { DODGE = { value = 1 } } },
        { capturedAt = "5", rows = { DODGE = { value = 1 } } },
        { capturedAt = 0 / 0, rows = { DODGE = { value = 1 } } },
        { capturedAt = 5, rows = {} },
        { capturedAt = 5 },
        { capturedAt = 5, rows = { DODGE = { value = "x" } } },
    }
    for i, stats in ipairs(cases) do
        local g = fix({ name = "Sila", stats = stats })
        assert_eq(g.stats, nil, "unusable stats case " .. i .. " dropped")
    end
end

-- A record saved without stats stays without them.
function tests.StatsAbsentStaysAbsent(_, assert_eq)
    local g = fix({ name = "Sila" })
    assert_eq(g.stats, nil, "no stats stays no stats")
end

-- Collapsed groups keep only known group ids set to true.
function tests.CollapsedGroupsSanitized(_, assert_eq)
    local db = Gear.EnsureDB({
        settings = {
            statsCollapsed = { MELEE = true, BOGUS = true, BASE = false, DEFENSE = "yes" },
        },
    })
    local collapsed = db.settings.statsCollapsed
    assert_eq(collapsed.MELEE, true, "MELEE kept")
    assert_eq(collapsed.BOGUS, nil, "unknown group dropped")
    assert_eq(collapsed.BASE, nil, "false entry dropped")
    assert_eq(collapsed.DEFENSE, nil, "non-boolean entry dropped")
    local count = 0
    for _ in pairs(collapsed) do
        count = count + 1
    end
    assert_eq(count, 1, "one entry left")

    db = Gear.EnsureDB({ settings = { statsCollapsed = "x" } })
    assert_eq(type(db.settings.statsCollapsed), "table", "string collapses to a table")
    assert_eq(next(db.settings.statsCollapsed), nil, "string case is empty")

    db = Gear.EnsureDB({})
    assert_eq(type(db.settings.statsCollapsed), "table", "missing settings still give a table")
    assert_eq(next(db.settings.statsCollapsed), nil, "missing case is empty")
end

return tests
