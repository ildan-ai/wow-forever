local ns = ...
_ = ns
local fixture = loadfile("tests/mehloskills_plan_fixture.lua")
assert(fixture, "cannot load plan fixture")
local F = fixture()
local tests = {}

-- one shared world: the common G1 Blacksmithing setup the plan tests build on
local function world(skill, recipes)
    local db = {}
    F.char(db, "G1", "Mehl", "Oc")
    F.prof(db, "G1", "Blacksmithing", skill or 210, 300, recipes)
    return db, F.bagsDB()
end

tests.overlap_known_first = function(_, assert_eq)
    local db, b = world(210, { F.recipe(1, "Axe", false, 101, nil, nil), F.recipe(2, "Spurs", true, 102, nil, nil) })
    local x = F.step("Blacksmithing", "Axe", 101, 210, 215, { { id = 100, n = 2 } })
    local y = F.step("Blacksmithing", "Spurs", 102, 210, 225, { { id = 200, n = 2 } })
    F.hold(b, "G1", "bags", 100, 50, nil)
    local ok, res = pcall(F.build, db, b, { x, y }, nil,
        { { guid = "G1", profession = "Blacksmithing", levels = 15 } })
    assert_eq(ok, true, "build runs")
    local pick = res.picks[1]
    assert_eq(pick.ok, true, "pick is good")
    assert_eq(pick.noSteps, false, "route covered the range")
    assert_eq(#pick.steps, 1, "the overlap collapsed to one step")
    local st = pick.steps[1]
    assert_eq(st.recipe, "Spurs", "the known recipe wins the overlap")
    assert_eq(st.from, 210, "step starts at skill")
    assert_eq(st.to, 225, "step ends at target")
    assert_eq(st.minCrafts, 15, "minCrafts is the floor to - from")
    assert_eq(st.known, "yes", "known flag comes from the saved recipe")
end

tests.overlap_materials_then_order = function(_, assert_eq)
    -- both recipes unknown, so materials are the first tiebreak and route order the last
    local x = F.step("Blacksmithing", "Axe", 101, 210, 215, { { id = 100, n = 2 } })
    local y = F.step("Blacksmithing", "Spurs", 102, 210, 225, { { id = 200, n = 2 } })

    -- (a) stock only covers Y's reagent, so Y wins despite being later
    local dbA, bA = world()
    F.hold(bA, "G1", "bags", 200, 10, nil)
    local okA, resA = pcall(F.build, dbA, bA, { x, y }, nil,
        { { guid = "G1", profession = "Blacksmithing", levels = 15 } })
    assert_eq(okA, true, "build runs with bags")
    local pickA = resA.picks[1]
    assert_eq(pickA.ok, true, "pick is good")
    assert_eq(#pickA.steps, 1, "material advantage picks one step")
    local stA = pickA.steps[1]
    assert_eq(stA.recipe, "Spurs", "the craftable recipe wins")
    assert_eq(stA.from, 210, "step starts at skill")
    assert_eq(stA.to, 225, "step ends at target")
    assert_eq(stA.minCrafts, 15, "minCrafts spans the whole range")
    assert_eq(stA.known, "unknown", "no saved recipe means unknown")

    -- (b) no bags db at all: materials are equal, so route order decides
    local dbB = {}
    F.char(dbB, "G1", "Mehl", "Oc")
    F.prof(dbB, "G1", "Blacksmithing", 210, 300, nil)
    local okB, resB = pcall(F.build, dbB, nil, { x, y }, nil,
        { { guid = "G1", profession = "Blacksmithing", levels = 15 } })
    assert_eq(okB, true, "build runs without bags")
    local pickB = resB.picks[1]
    assert_eq(pickB.ok, true, "pick is good")
    assert_eq(#pickB.steps, 2, "route order splits the range")
    assert_eq(pickB.steps[1].recipe, "Axe", "earlier route entry goes first")
    assert_eq(pickB.steps[1].from, 210, "first step starts at skill")
    assert_eq(pickB.steps[1].to, 215, "first step ends at its route end")
    assert_eq(pickB.steps[1].minCrafts, 5, "first step minCrafts")
    assert_eq(pickB.steps[2].recipe, "Spurs", "later route entry goes second")
    assert_eq(pickB.steps[2].from, 215, "second step starts where the first ended")
    assert_eq(pickB.steps[2].to, 225, "second step ends at target")
    assert_eq(pickB.steps[2].minCrafts, 10, "second step minCrafts")

    -- (c) ten of each reagent gives five crafts on both sides, so route order again
    local dbC, bC = world()
    F.hold(bC, "G1", "bags", 100, 10, nil)
    F.hold(bC, "G1", "bags", 200, 10, nil)
    local okC, resC = pcall(F.build, dbC, bC, { x, y }, nil,
        { { guid = "G1", profession = "Blacksmithing", levels = 15 } })
    assert_eq(okC, true, "build runs with even stock")
    local pickC = resC.picks[1]
    assert_eq(pickC.ok, true, "pick is good")
    assert_eq(#pickC.steps, 2, "a tie falls back to route order")
    assert_eq(pickC.steps[1].recipe, "Axe", "earlier route entry goes first")
    assert_eq(pickC.steps[1].from, 210, "first step starts at skill")
    assert_eq(pickC.steps[1].to, 215, "first step ends at its route end")
    assert_eq(pickC.steps[2].recipe, "Spurs", "later route entry goes second")
    assert_eq(pickC.steps[2].from, 215, "second step starts where the first ended")
    assert_eq(pickC.steps[2].to, 225, "second step ends at target")
end

tests.yield_flags = function(_, assert_eq)
    -- skill starts at 100 here, so the six route steps cover the whole ask
    local specs = {
        { name = "S1", out = 1, from = 100, to = 110, extra = { diff = 0 } },
        { name = "S2", out = 2, from = 110, to = 120, extra = { diff = 1 } },
        { name = "S3", out = 3, from = 120, to = 130, extra = { diff = 2 } },
        { name = "S4", out = 4, from = 130, to = 140, extra = { diff = 3 } },
        { name = "S5", out = 5, from = 140, to = 150, extra = { diff = 0, trivial = 140 } },
        { name = "S6", out = 6, from = 150, to = 160, extra = { diff = 0, trivial = 200 } },
    }
    local recipes = {}
    local steps = {}
    for i = 1, #specs do
        local s = specs[i]
        recipes[i] = F.recipe(i, s.name, true, s.out, { { id = 1, n = 1 } }, s.extra)
        steps[i] = F.step("Blacksmithing", s.name, s.out, s.from, s.to, { { id = 1, n = 1 } })
    end
    local db, b = world(100, recipes)
    F.hold(b, "G1", "bags", 1, 200, nil)
    local ok, res = pcall(F.build, db, b, steps, nil,
        { { guid = "G1", profession = "Blacksmithing", levels = 60 } })
    assert_eq(ok, true, "build runs")
    local pick = res.picks[1]
    assert_eq(pick.ok, true, "pick is good")
    assert_eq(#pick.steps, 6, "each route entry becomes one step")
    local want = { nil, "yellow", "green", "grey", "grey", nil }
    for i = 1, 6 do
        local st = pick.steps[i]
        assert_eq(st.recipe, specs[i].name, "steps keep route order")
        assert_eq(st.yield, want[i], "yield flag " .. tostring(i))
        assert_eq(st.minCrafts, 10, "minCrafts per step " .. tostring(i))
    end
end

tests.bad_input_never_throws = function(_, assert_eq)
    -- (a) broken worlds still return a shaped result
    local ok1, r1 = pcall(F.build, nil, nil, {}, nil, nil)
    assert_eq(ok1, true, "nil skills does not throw")
    assert_eq(type(r1.picks), "table", "nil skills still gives picks")
    assert_eq(type(r1.sendNow), "table", "sendNow stays a table")
    assert_eq(#r1.sendNow, 0, "sendNow empty")
    assert_eq(type(r1.sendAfter), "table", "sendAfter stays a table")
    assert_eq(#r1.sendAfter, 0, "sendAfter empty")
    assert_eq(type(r1.craft), "table", "craft stays a table")
    assert_eq(#r1.craft, 0, "craft empty")
    assert_eq(type(r1.buy), "table", "buy stays a table")
    assert_eq(#r1.buy, 0, "buy empty")
    assert_eq(type(r1.unpriced), "table", "unpriced stays a table")
    assert_eq(#r1.unpriced, 0, "unpriced empty")
    assert_eq(type(r1.learn), "table", "learn stays a table")
    assert_eq(#r1.learn, 0, "learn empty")

    local ok2, r2 = pcall(F.build, {}, nil, {}, nil, {})
    assert_eq(ok2, true, "empty world does not throw")
    assert_eq(type(r2.picks), "table", "empty world still gives picks")
    assert_eq(#r2.picks, 0, "no picks asked means no picks back")
    assert_eq(#r2.sendNow, 0, "sendNow empty")
    assert_eq(#r2.sendAfter, 0, "sendAfter empty")
    assert_eq(#r2.craft, 0, "craft empty")
    assert_eq(#r2.buy, 0, "buy empty")
    assert_eq(#r2.unpriced, 0, "unpriced empty")
    assert_eq(#r2.learn, 0, "learn empty")

    local ok3, r3 = pcall(F.build, { characters = "x" }, nil, {}, nil,
        { { guid = "G1", profession = "Blacksmithing", levels = 5 } })
    assert_eq(ok3, true, "broken characters field does not throw")
    assert_eq(type(r3.picks), "table", "broken world still gives picks")
    assert_eq(#r3.picks, 1, "one pick asked means one pick back")
    assert_eq(r3.picks[1].ok, false, "broken world rejects the pick")
    assert_eq(r3.picks[1].reason, "unknown-character", "missing character table is reported")
    assert_eq(#r3.picks[1].steps, 0, "bad pick has no steps")
    assert_eq(#r3.picks[1].gaps, 0, "bad pick has no gaps")
    assert_eq(#r3.sendNow, 0, "sendNow empty")
    assert_eq(#r3.sendAfter, 0, "sendAfter empty")
    assert_eq(#r3.craft, 0, "craft empty")
    assert_eq(#r3.buy, 0, "buy empty")
    assert_eq(#r3.unpriced, 0, "unpriced empty")
    assert_eq(#r3.learn, 0, "learn empty")

    -- (b) every rejection reason, then one good pick past them all
    local db = {}
    F.char(db, "G1", "Mehl", "Oc")
    F.prof(db, "G1", "Blacksmithing", 100, 300, nil)
    db.characters.G2 = { name = "Bad", professions = "x" }
    db.characters.G3 = { name = "Three", professions = { Tailoring = { skill = "x" } } }
    local picks = {
        "x",
        { guid = 5 },
        { guid = "G1" },
        { guid = "G9", profession = "Alchemy", levels = 5 },
        { guid = "G1", profession = "Alchemy", levels = 5 },
        { guid = "G2", profession = "Alchemy", levels = 5 },
        { guid = "G3", profession = "Tailoring", levels = 5 },
        { guid = "G1", profession = "Blacksmithing", levels = 0 },
        { guid = "G1", profession = "Blacksmithing", levels = -2 },
        { guid = "G1", profession = "Blacksmithing", levels = "x" },
        { guid = "G1", profession = "Blacksmithing", levels = 2.5 },
        { guid = "G1", profession = "Blacksmithing", levels = 5 },
    }
    local ok, res = pcall(F.build, db, nil, {}, nil, picks)
    assert_eq(ok, true, "rejecting bad picks does not throw")
    assert_eq(#res.picks, 12, "every pick gets an entry")
    local reasons = {
        "bad-pick",
        "bad-pick",
        "bad-pick",
        "unknown-character",
        "no-profession",
        "no-profession",
        "no-profession",
        "bad-levels",
        "bad-levels",
        "bad-levels",
        "bad-levels",
    }
    for i = 1, #reasons do
        local p = res.picks[i]
        assert_eq(p.ok, false, "pick " .. tostring(i) .. " is rejected")
        assert_eq(p.reason, reasons[i], "pick " .. tostring(i) .. " reason")
        assert_eq(#p.steps, 0, "pick " .. tostring(i) .. " has no steps")
        assert_eq(#p.gaps, 0, "pick " .. tostring(i) .. " has no gaps")
    end
    local last = res.picks[12]
    assert_eq(last.ok, true, "the valid pick still plans")
    assert_eq(#last.gaps, 1, "empty route leaves one gap")
    assert_eq(last.gaps[1].from, 100, "gap starts at skill")
    assert_eq(last.gaps[1].to, 105, "gap ends at target")
end

return tests
