local ns = ...

local fixture = loadfile("tests/mehloskills_plan_fixture.lua")
assert(fixture, "cannot load plan fixture")
local F = fixture()

_ = ns

local tests = {}

-- Numeric keys must not break iteration over mixed character and profession maps.
tests.mixed_key_maps = function(_, assert_eq)
    local db = {}
    F.char(db, "G1", "Mehl", "Oc")
    F.prof(db, "G1", "Blacksmithing", 100, 300, {
        F.recipe(1, "Bars A", true, 900, { { id = 5, qty = 1 } }, nil),
    })
    db.characters[1] = { name = "x", professions = {} }
    db.characters.G1.professions[1] = { recipes = {} }
    local steps = { F.step("Blacksmithing", "Bars A", 900, 100, 200, { { id = 5, n = 1 } }) }
    local ok, res = pcall(F.build, db, nil, steps, nil, { { guid = "G1", profession = "Blacksmithing", levels = 5 } })
    assert_eq(ok, true, "build does not error on mixed keys")
    assert_eq(res.picks[1].ok, true, "pick ok")
end

-- When several characters saved the same recipe id the largest makes count wins.
tests.larger_output_count_wins = function(_, assert_eq)
    local db = {}
    F.char(db, "G1", "Mehl", "Oc")
    F.prof(db, "G1", "Blacksmithing", 100, 300, { F.recipe(1, "Bars A", true, 900, nil, { makes = 1 }) })
    F.char(db, "G2", "Mehl", "Oa")
    F.prof(db, "G2", "Mining", 100, 300, { F.recipe(1, "Bars A", true, 900, nil, { makes = 2 }) })
    local steps = { F.step("Blacksmithing", "Bars A", 900, 100, 200, { { id = 5, n = 1 } }) }
    local res = F.build(db, nil, steps, nil, { { guid = "G1", profession = "Blacksmithing", levels = 10 } })
    assert_eq(res.picks[1].steps[1].makes, 2, "larger makes wins")
end

-- A later pick served by the left-over of a first pick's craft is still contested
-- but must report no shortfall once the craft output is counted.
tests.contested_made_is_not_short = function(_, assert_eq)
    local db = {}
    F.char(db, "G1", "Mehl", "Oc")
    F.prof(db, "G1", "Blacksmithing", 100, 300, nil)
    F.char(db, "G2", "Mehl", "Oa")
    F.prof(db, "G2", "Engineering", 100, 300, { F.recipe(7, "Make100", true, 100, { { id = 1, qty = 1 } }, { makes = 2 }) })
    F.char(db, "G3", "Mehl", "Ot")
    local bagsDB = F.bagsDB()
    F.hold(bagsDB, "G3", "bags", 100, 2, nil)
    local steps = {
        F.step("Blacksmithing", "Use100", 900, 100, 200, { { id = 100, n = 3 } }),
        F.step("Engineering", "Use100b", 901, 100, 200, { { id = 100, n = 1 } }),
    }
    local res = F.build(db, bagsDB, steps, nil, {
        { guid = "G1", profession = "Blacksmithing", levels = 1 },
        { guid = "G2", profession = "Engineering", levels = 1 },
    })
    assert_eq(#res.contested, 1, "one contested item")
    local c = res.contested[1]
    assert_eq(c.item, 100, "contested item")
    assert_eq(c.first.pick, 1, "first pick index")
    assert_eq(c.first.got, 2, "first got")
    assert_eq(c.later.pick, 2, "later pick index")
    assert_eq(c.later.wanted, 1, "later wanted")
    assert_eq(c.later.got, 0, "later got")
    assert_eq(c.later.lost, 1, "later lost")
    assert_eq(c.later.made, 1, "later made")
    assert_eq(c.later.short, 0, "craft output covers the shortfall")
end

-- Repeated route entries with the same name but different outputs stay
-- distinct in both the steps and the learn lists.
tests.learn_keeps_distinct_outputs = function(_, assert_eq)
    local db = {}
    F.char(db, "G1", "Mehl", "Oc")
    F.prof(db, "G1", "Blacksmithing", 100, 300, nil)
    local steps = {
        F.step("Blacksmithing", "Same", 1, 100, 110, { { id = 5, n = 1 } }),
        F.step("Blacksmithing", "Same", 2, 110, 120, { { id = 5, n = 1 } }),
    }
    local res = F.build(db, nil, steps, nil, { { guid = "G1", profession = "Blacksmithing", levels = 20 } })
    assert_eq(#res.picks[1].steps, 2, "two steps")
    assert_eq(#res.learn, 2, "two learn entries")
end

-- Reagent counts below one unit cannot be crafted or bought, so they are
-- dropped while the remaining reagents keep their computed need.
tests.fractional_reagent_ignored = function(_, assert_eq)
    local db = {}
    F.char(db, "G1", "Mehl", "Oc")
    F.prof(db, "G1", "Blacksmithing", 100, 300, nil)
    local steps = { F.step("Blacksmithing", "Odd", 1, 100, 110, { { id = 5, n = 0.5 }, { id = 6, n = 2 } }) }
    local res = F.build(db, nil, steps, nil, { { guid = "G1", profession = "Blacksmithing", levels = 10 } })
    local needs = res.picks[1].steps[1].needs
    assert_eq(#needs, 1, "fractional reagent dropped")
    assert_eq(needs[1].item, 6, "remaining reagent item")
    assert_eq(needs[1].need, 20, "remaining reagent need")
end

-- Numeric character keys must not be treated as makers, so the reagent of
-- a recipe only they know ends up unpriced instead of crafted.
tests.mixed_key_makers = function(_, assert_eq)
    local db = {}
    F.char(db, "G1", "Mehl", "Oc")
    F.prof(db, "G1", "Blacksmithing", 100, 300, nil)
    db.characters[1] = { name = "x", professions = { Mining = { skill = 1, max = 1, recipes = { F.recipe(7, "Smelt A", true, 2841, { { id = 2840, qty = 1 } }, nil) } } } }
    db.characters[2] = { name = "y", professions = { Mining = { skill = 1, max = 1, recipes = { F.recipe(8, "Smelt B", true, 2841, { { id = 2840, qty = 1 } }, nil) } } } }
    local steps = { F.step("Blacksmithing", "Bracers", 2868, 100, 200, { { id = 2841, n = 3 } }) }
    local ok, res = pcall(F.build, db, nil, steps, nil, { { guid = "G1", profession = "Blacksmithing", levels = 1 } })
    assert_eq(ok, true, "build does not error on numeric key makers")
    assert_eq(res.picks[1].ok, true, "pick ok")
    assert_eq(#res.craft, 0, "numeric key is never a maker")
    assert_eq(#res.unpriced, 1, "one unpriced entry")
    assert_eq(res.unpriced[1].item, 2841, "unpriced item")
    assert_eq(res.unpriced[1].count, 3, "unpriced count")
end

-- A crafted output granted to an earlier pick still counts as made for a
-- later contested pick, so its own craft of the item is not a shortfall.
tests.contested_crafted_counts_as_made = function(_, assert_eq)
    local db = {}
    F.char(db, "G1", "Mehl", "Oc")
    F.prof(db, "G1", "Blacksmithing", 100, 300, nil)
    F.char(db, "G2", "Mehl", "Oa")
    F.prof(db, "G2", "Engineering", 100, 300, nil)
    F.char(db, "G3", "Mehl", "Ot")
    F.prof(db, "G3", "Mining", 100, 300, { F.recipe(7, "Make100", true, 100, { { id = 1, qty = 1 } }, nil) })
    local bagsDB = F.bagsDB()
    F.hold(bagsDB, "G2", "bags", 100, 2, nil)
    local steps = {
        F.step("Blacksmithing", "Use100", 900, 100, 200, { { id = 100, n = 2 } }),
        F.step("Engineering", "Use100b", 901, 100, 200, { { id = 100, n = 2 } }),
    }
    local res = F.build(db, bagsDB, steps, nil, {
        { guid = "G1", profession = "Blacksmithing", levels = 1 },
        { guid = "G2", profession = "Engineering", levels = 1 },
    })
    assert_eq(#res.contested, 1, "one contested item")
    local c = res.contested[1]
    assert_eq(c.first.pick, 1, "first pick index")
    assert_eq(c.first.got, 2, "first got")
    assert_eq(c.later.pick, 2, "later pick index")
    assert_eq(c.later.wanted, 2, "later wanted")
    assert_eq(c.later.got, 0, "later got")
    assert_eq(c.later.lost, 2, "later lost")
    assert_eq(c.later.made, 2, "later made")
    assert_eq(c.later.short, 0, "craft output covers the shortfall")
end

return tests
