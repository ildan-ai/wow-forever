local ns = ...

local fixture = loadfile("tests/mehloskills_plan_fixture.lua")
assert(fixture, "cannot load plan fixture")
local F = fixture()

_ = ns

local tests = {}

-- Shared world: three characters, two crafting professions, one bystander.
local function world()
    local db = {}
    F.char(db, "G1", "Mehl", "Oc")
    F.prof(db, "G1", "Blacksmithing", 100, 300, nil)
    F.char(db, "G2", "Mehl", "Oa")
    F.prof(db, "G2", "Engineering", 100, 300, nil)
    F.char(db, "G3", "Mehl", "Ot")
    return db, F.bagsDB()
end

local STEP_BS = F.step("Blacksmithing", "Bars A", 900, 100, 200, { { id = 100, n = 2 } })
local STEP_EN = F.step("Engineering", "Tube", 901, 100, 200, { { id = 100, n = 6 } })

local function p1(levels)
    return { guid = "G1", profession = "Blacksmithing", levels = levels }
end

local function p2(levels)
    return { guid = "G2", profession = "Engineering", levels = levels }
end

tests.learn_list = function(_, assert_eq)
    local db, _ = world()
    F.prof(db, "G1", "Blacksmithing", 100, 300,
        { F.recipe(1, "Bars A", false, 900, nil, nil) })
    local steps = {
        STEP_BS,
        -- The Engineering entry starts at 90 while G2 already stands at 100.
        F.step("Engineering", "Tube", 901, 90, 200, { { id = 100, n = 6 } }),
    }
    local res = F.build(db, nil, steps, nil, { p1(5), p2(5), p1(5) })

    -- The third pick repeats the first recipe and adds nothing new.
    assert_eq(#res.learn, 2, "one learn per recipe per character")
    assert_eq(F.same(res.learn[1], {
        guid = "G1",
        name = "Mehl Oc",
        profession = "Blacksmithing",
        recipe = "Bars A",
        atSkill = 100,
        known = "no",
    }), true, "unlearned saved recipe flagged")
    assert_eq(F.same(res.learn[2], {
        guid = "G2",
        name = "Mehl Oa",
        profession = "Engineering",
        recipe = "Tube",
        atSkill = 90,
        known = "unknown",
    }), true, "unsaved recipe flagged unknown")

    -- A recipe already learned never shows up in the learn list.
    local db2 = world()
    F.prof(db2, "G1", "Blacksmithing", 100, 300,
        { F.recipe(1, "Bars A", true, 900, nil, nil) })
    local res2 = F.build(db2, nil, { STEP_BS }, nil, { p1(5) })
    assert_eq(#res2.learn, 0, "learned recipe not listed")
end

tests.contested_two_picks = function(_, assert_eq)
    local db, bags = world()
    F.hold(bags, "G3", "bags", 100, 39, nil)
    local res = F.build(db, bags, { STEP_BS, STEP_EN }, nil, { p1(20), p2(4) })

    -- The small later pick loses everything once the first pick drains the pool.
    assert_eq(#res.contested, 1, "one contested item")
    local c = res.contested[1]
    assert_eq(c.item, 100, "contested item")
    assert_eq(F.same(c.first, {
        pick = 1,
        guid = "G1",
        name = "Mehl Oc",
        got = 39,
    }), true, "first pick served")
    assert_eq(F.same(c.later, {
        pick = 2,
        guid = "G2",
        name = "Mehl Oa",
        wanted = 24,
        got = 0,
        lost = 24,
        made = 0,
        short = 24,
    }), true, "later pick loses out")

    -- Enough stock for both picks removes the contest entirely.
    local db2, bags2 = world()
    F.hold(bags2, "G3", "bags", 100, 100, nil)
    local res2 = F.build(db2, bags2, { STEP_BS, STEP_EN }, nil, { p1(20), p2(4) })
    assert_eq(#res2.contested, 0, "ample stock not contested")

    -- Without any stock nobody was served first, so nobody lost.
    local db3 = world()
    local res3 = F.build(db3, nil, { STEP_BS, STEP_EN }, nil, { p1(20), p2(4) })
    assert_eq(#res3.contested, 0, "missing stock not contested")
end

tests.record_ages = function(_, assert_eq)
    local db, bags = world()
    F.hold(bags, "G1", "bank", 100, 5, { seen = 300 })
    F.hold(bags, "G3", "bags", 100, 10, { seen = 500 })
    -- Item 777 is never used by any pick, so its older stamp must not win.
    F.hold(bags, "G3", "bank", 777, 1, { seen = 50 })
    F.hold(bags, "G2", "bags", 100, 2, nil)
    -- An unstamped record must be reported separately, not as the oldest.
    bags.characters.G2.lastSeen = nil
    local res = F.build(db, bags, { STEP_BS }, nil, { p1(10) })

    -- The plan needs 20: G1 bank 5, G2 bags 2, G3 bags 10, short 3.
    assert_eq(F.same(res.oldest, {
        seen = 300,
        guid = "G1",
        name = "Mehl Oc",
        place = "bank",
    }), true, "oldest used stamp wins")
    assert_eq(#res.undated, 1, "one unstamped record")
    assert_eq(F.same(res.undated[1], {
        guid = "G2",
        name = "Mehl Oa",
        place = "bags",
    }), true, "unstamped record listed")

    -- No stock facts at all means no oldest record and no undated record.
    local db2 = world()
    local res2 = F.build(db2, nil, { STEP_BS }, nil, { p1(10) })
    assert_eq(res2.oldest, nil, "missing stock has no oldest")
    assert_eq(#res2.undated, 0, "missing stock has no undated")
end

tests.banks_unrecorded = function(_, assert_eq)
    local db, bags = world()
    local res = F.build(db, bags, { STEP_BS }, nil, { p1(5) },
        { banks = { G1 = true } })
    assert_eq(res.banksKnown, true, "banks table known")
    assert_eq(#res.banksUnrecorded, 2, "two characters not in banks")
    assert_eq(F.same(res.banksUnrecorded[1], {
        guid = "G2",
        name = "Mehl Oa",
    }), true, "G2 unrecorded")
    assert_eq(F.same(res.banksUnrecorded[2], {
        guid = "G3",
        name = "Mehl Ot",
    }), true, "G3 unrecorded")

    -- Without a banks table nothing can be called unrecorded.
    local db2, bags2 = world()
    local res2 = F.build(db2, bags2, { STEP_BS }, nil, { p1(5) })
    assert_eq(res2.banksKnown, false, "banks table unknown")
    assert_eq(#res2.banksUnrecorded, 0, "no banks table means no list")
end

tests.send_order_stable = function(_, assert_eq)
    local db, bags = world()
    F.hold(bags, "G3", "bags", 100, 4, nil)
    F.hold(bags, "G3", "mail", 100, 4, nil)
    F.hold(bags, "G2", "bags", 100, 4, nil)
    local res = F.build(db, bags, { STEP_BS }, nil, { p1(5) })

    -- The need is 10 and each holding covers part of it in a fixed order.
    assert_eq(#res.sendNow, 3, "three sends")
    assert_eq(res.sendNow[1].from, "G2", "first send from G2")
    assert_eq(res.sendNow[1].to, "G1", "first send to G1")
    assert_eq(res.sendNow[1].item, 100, "first send item")
    assert_eq(res.sendNow[1].count, 4, "first send count")
    assert_eq(res.sendNow[1].place, "bags", "first send place")
    assert_eq(res.sendNow[2].from, "G3", "second send from G3")
    assert_eq(res.sendNow[2].to, "G1", "second send to G1")
    assert_eq(res.sendNow[2].item, 100, "second send item")
    assert_eq(res.sendNow[2].count, 4, "second send count")
    assert_eq(res.sendNow[2].place, "bags", "second send place")
    assert_eq(res.sendNow[3].from, "G3", "third send from G3")
    assert_eq(res.sendNow[3].to, "G1", "third send to G1")
    assert_eq(res.sendNow[3].item, 100, "third send item")
    assert_eq(res.sendNow[3].count, 2, "third send count")
    assert_eq(res.sendNow[3].place, "mail", "third send place")

    -- Building the same world twice must give byte-identical results.
    local db2, bags2 = world()
    F.hold(bags2, "G3", "bags", 100, 4, nil)
    F.hold(bags2, "G3", "mail", 100, 4, nil)
    F.hold(bags2, "G2", "bags", 100, 4, nil)
    local res2 = F.build(db2, bags2, { STEP_BS }, nil, { p1(5) })
    assert_eq(F.same(res.sendNow, res2.sendNow), true, "send order is stable")
end

return tests
