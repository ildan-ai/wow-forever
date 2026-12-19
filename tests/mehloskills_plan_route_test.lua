local ns = ...

local fixture = loadfile("tests/mehloskills_plan_fixture.lua")
assert(fixture, "cannot load plan fixture")
local F = fixture()

_ = ns

local tests = {}

-- makes a fresh skills db and bags db so each world stays independent
local function world()
    local db = {}
    F.char(db, "G1", "Mehl", "Oc")
    return db, F.bagsDB()
end

local function pick(prof, levels)
    return { guid = "G1", profession = prof, levels = levels }
end

tests.route_next_levels = function(_, assert_eq)
    local db = {}
    F.char(db, "G1", "Mehl", "Oc")
    F.prof(db, "G1", "Blacksmithing", 103, 150,
        { F.recipe(1, "Bracers", true, 2868, nil, nil), F.recipe(2, "Boots", false, 3482, nil, nil) })
    local steps = {
        F.step("Blacksmithing", "Bracers", 2868, 95, 115, { { id = 2841, n = 5 } }),
        F.step("Blacksmithing", "Boots", 3482, 115, 130, { { id = 2841, n = 6 } }),
    }
    local res = F.build(db, nil, steps, nil, { pick("Blacksmithing", 20) })
    local p = res.picks[1]
    assert_eq(p.ok, true, "pick ok")
    assert_eq(p.name, "Mehl Oc", "pick name")
    assert_eq(p.guid, "G1", "pick guid")
    assert_eq(p.profession, "Blacksmithing", "pick profession")
    assert_eq(p.from, 103, "from")
    assert_eq(p.requested, 123, "requested")
    assert_eq(p.target, 123, "target")
    assert_eq(p.capped, false, "capped")
    assert_eq(p.max, 150, "max")
    assert_eq(#p.gaps, 0, "no gaps")
    assert_eq(#p.steps, 2, "two steps")
    local s1 = p.steps[1]
    assert_eq(s1.from, 103, "step1 from")
    assert_eq(s1.to, 115, "step1 to")
    assert_eq(s1.recipe, "Bracers", "step1 recipe")
    assert_eq(s1.out, 2868, "step1 out")
    assert_eq(s1.minCrafts, 12, "step1 minCrafts")
    assert_eq(s1.known, "yes", "step1 known")
    local s2 = p.steps[2]
    assert_eq(s2.from, 115, "step2 from")
    assert_eq(s2.to, 123, "step2 to")
    assert_eq(s2.recipe, "Boots", "step2 recipe")
    assert_eq(s2.out, 3482, "step2 out")
    assert_eq(s2.minCrafts, 8, "step2 minCrafts")
    assert_eq(s2.known, "no", "step2 known")
end

tests.known_states = function(_, assert_eq)
    local db = {}
    F.char(db, "G1", "Mehl", "Oc")
    F.prof(db, "G1", "Blacksmithing", 100, 300, {
        F.recipe(1, "A", true, 11, nil, nil),
        F.recipe(2, "B", false, 12, nil, nil),
        F.recipe(3, "Other Name", true, 9999, nil, nil),
    })
    local r = { { id = 1, n = 1 } }
    local steps = {
        F.step("Blacksmithing", "A", 11, 100, 110, r),
        F.step("Blacksmithing", "B", 12, 110, 120, r),
        F.step("Blacksmithing", "C", 13, 120, 130, r),
        F.step("Blacksmithing", "Route Name", 9999, 130, 140, r),
    }
    local res = F.build(db, nil, steps, nil, { pick("Blacksmithing", 40) })
    local p = res.picks[1]
    assert_eq(#p.steps, 4, "four steps")
    assert_eq(p.steps[1].known, "yes", "A known yes")
    assert_eq(p.steps[2].known, "no", "B known no")
    assert_eq(p.steps[3].known, "unknown", "C not saved")
    assert_eq(p.steps[4].known, "yes", "matched by out item")
    assert_eq(p.steps[4].to, 140, "last step end")
end

tests.cap_at_max = function(_, assert_eq)
    local db = {}
    F.char(db, "G1", "Mehl", "Oc")
    F.prof(db, "G1", "Blacksmithing", 290, 300, { F.recipe(1, "Spurs", true, 5, nil, nil) })
    local steps = { F.step("Blacksmithing", "Spurs", 5, 270, 300, { { id = 1, n = 1 } }) }
    local res = F.build(db, nil, steps, nil, { pick("Blacksmithing", 20) })
    local p = res.picks[1]
    assert_eq(p.ok, true, "pick ok")
    assert_eq(p.from, 290, "from")
    assert_eq(p.requested, 310, "requested")
    assert_eq(p.target, 300, "target capped at max")
    assert_eq(p.capped, true, "capped")
    assert_eq(#p.steps, 1, "one step")
    assert_eq(p.steps[1].from, 290, "step from")
    assert_eq(p.steps[1].to, 300, "step to")
    assert_eq(p.steps[1].minCrafts, 10, "minCrafts")
    assert_eq(#p.gaps, 0, "no gaps")

    local db2 = {}
    F.char(db2, "G1", "Mehl", "Oc")
    F.prof(db2, "G1", "Blacksmithing", 300, 300, nil)
    local res2 = F.build(db2, nil, steps, nil, { pick("Blacksmithing", 5) })
    local p2 = res2.picks[1]
    assert_eq(p2.ok, true, "second pick ok")
    assert_eq(p2.target, 300, "second target")
    assert_eq(p2.capped, true, "second capped")
    assert_eq(p2.requested, 305, "second requested")
    assert_eq(#p2.steps, 0, "no steps at max")
    assert_eq(#p2.gaps, 0, "no gaps at max")
end

tests.gap_reported = function(_, assert_eq)
    local db = {}
    F.char(db, "G1", "Mehl", "Oc")
    F.prof(db, "G1", "Blacksmithing", 40, 300, nil)
    local steps = {
        F.step("Blacksmithing", "A", 1, 1, 50, { { id = 1, n = 1 } }),
        F.step("Blacksmithing", "B", 2, 70, 100, { { id = 1, n = 1 } }),
    }
    local res = F.build(db, nil, steps, nil, { pick("Blacksmithing", 50) })
    local p = res.picks[1]
    assert_eq(#p.steps, 2, "two steps")
    assert_eq(p.steps[1].recipe, "A", "step1 recipe")
    assert_eq(p.steps[1].from, 40, "step1 from")
    assert_eq(p.steps[1].to, 50, "step1 to")
    assert_eq(p.steps[1].minCrafts, 10, "step1 minCrafts")
    assert_eq(p.steps[2].recipe, "B", "step2 recipe")
    assert_eq(p.steps[2].from, 70, "step2 from")
    assert_eq(p.steps[2].to, 90, "step2 to")
    assert_eq(p.steps[2].minCrafts, 20, "step2 minCrafts")
    assert_eq(#p.gaps, 1, "one gap")
    assert_eq(F.same(p.gaps[1], { from = 50, to = 70, reason = "no-step" }), true, "gap bounds")

    F.prof(db, "G1", "Herbalism", 10, 75, nil)
    local res2 = F.build(db, nil, steps, nil, { pick("Herbalism", 15) })
    local p2 = res2.picks[1]
    assert_eq(p2.ok, true, "herbalism pick ok")
    assert_eq(#p2.steps, 0, "herbalism no steps")
    assert_eq(#p2.gaps, 1, "herbalism one gap")
    assert_eq(F.same(p2.gaps[1], { from = 10, to = 25, reason = "no-step" }), true, "herbalism gap bounds")
    assert_eq(p2.target, 25, "herbalism target")
    assert_eq(p2.capped, false, "herbalism not capped")
end

tests.no_steps_state = function(_, assert_eq)
    local db = {}
    F.char(db, "G1", "Mehl", "Oc")
    F.prof(db, "G1", "Herbalism", 10, 75, nil)
    local steps = { F.step("Blacksmithing", "A", 1, 95, 130, { { id = 1, n = 1 } }) }
    local res = F.build(db, nil, steps, nil, { pick("Herbalism", 15) })
    local p = res.picks[1]
    assert_eq(p.ok, true, "pick ok")
    assert_eq(p.noSteps, true, "noSteps set")
    assert_eq(#p.steps, 0, "no steps")
    assert_eq(#p.gaps, 1, "one gap")
    assert_eq(F.same(p.gaps[1], { from = 10, to = 25, reason = "no-step" }), true, "gap bounds")
    assert_eq(p.target, 25, "target")

    F.prof(db, "G1", "Blacksmithing", 103, 150, nil)
    local res2 = F.build(db, nil, steps, nil, { pick("Blacksmithing", 10) })
    local p2 = res2.picks[1]
    assert_eq(p2.noSteps, false, "blacksmithing has steps")
end

tests.huge_and_zero_points = function(_, assert_eq)
    local db = {}
    F.char(db, "G1", "Mehl", "Oc")
    F.prof(db, "G1", "Blacksmithing", 100, 300, nil)
    local steps = { F.step("Blacksmithing", "A", 1, 100, 300, { { id = 1, n = 1 } }) }

    local res = F.build(db, nil, steps, nil, { pick("Blacksmithing", 1000000000) })
    local p = res.picks[1]
    assert_eq(p.target, 300, "huge target")
    assert_eq(p.capped, true, "huge capped")
    assert_eq(p.requested, 1000000100, "huge requested")
    assert_eq(#p.steps, 1, "huge one step")
    assert_eq(p.steps[1].from, 100, "huge step from")
    assert_eq(p.steps[1].to, 300, "huge step to")
    assert_eq(p.steps[1].minCrafts, 200, "huge minCrafts")

    local res0 = F.build(db, nil, steps, nil, { pick("Blacksmithing", 0) })
    local p0 = res0.picks[1]
    assert_eq(p0.ok, false, "zero levels rejected")
    assert_eq(p0.reason, "bad-levels", "zero levels reason")

    local resBig = F.build(db, nil, steps, nil, { pick("Blacksmithing", 1e308) })
    assert_eq(resBig.picks[1].target, 300, "huge finite levels capped")

    local resInf = F.build(db, nil, steps, nil, { pick("Blacksmithing", math.huge) })
    local pInf = resInf.picks[1]
    assert_eq(pInf.ok, false, "infinite levels rejected")
    assert_eq(pInf.reason, "bad-levels", "infinite levels reason")

    local resFull = F.build(db, nil, steps, nil, { pick("Blacksmithing", 5) })
    local pFull = resFull.picks[1]
    assert_eq(#pFull.steps, 0, "full skill no steps")
    assert_eq(#pFull.gaps, 0, "full skill no gaps")
    assert_eq(pFull.capped, true, "full skill capped")

    local db2 = {}
    F.char(db2, "G1", "Mehl", "Oc")
    F.prof(db2, "G1", "Blacksmithing", 140, 150, nil)
    local steps2 = { F.step("Blacksmithing", "A", 1, 95, 130, { { id = 1, n = 1 } }) }
    local res2 = F.build(db2, nil, steps2, nil, { pick("Blacksmithing", 10) })
    local p2 = res2.picks[1]
    assert_eq(p2.target, 150, "past route target")
    assert_eq(#p2.steps, 0, "past route no steps")
    assert_eq(#p2.gaps, 1, "past route one gap")
    assert_eq(F.same(p2.gaps[1], { from = 140, to = 150, reason = "no-step" }), true, "past route gap bounds")
end

tests.known_by_name_only = function(_, assert_eq)
    local db = {}
    F.char(db, "G1", "Mehl", "Oc")
    F.prof(db, "G1", "Blacksmithing", 100, 300, {
        F.recipe(1, "Same Name", true, nil, nil, nil),
        F.recipe(2, "Other", false, 556, nil, nil),
    })
    local r = { { id = 1, n = 1 } }
    local steps = {
        F.step("Blacksmithing", "Same Name", 555, 100, 110, r),
        F.step("Blacksmithing", "Different", 556, 110, 120, r),
    }
    local res = F.build(db, nil, steps, nil, { pick("Blacksmithing", 10) })
    local p = res.picks[1]
    assert_eq(p.steps[1].known, "yes", "matched by name without out")
    assert_eq(p.steps[2].known, "no", "not learned with out match")

    F.prof(db, "G1", "Blacksmithing", 100, 300, nil)
    db.characters.G1.professions.Blacksmithing.recipesSeen = 5
    local steps2 = { F.step("Blacksmithing", "Same Name", 555, 100, 110, r) }
    local res2 = F.build(db, nil, steps2, nil, { pick("Blacksmithing", 10) })
    local p2 = res2.picks[1]
    assert_eq(p2.steps[1].known, "no", "seen scan means no not unknown")
end

return tests
