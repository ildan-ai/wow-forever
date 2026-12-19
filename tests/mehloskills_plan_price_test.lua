-- Tests for how the planner prices what must be bought.

local F = require("tests.mehloskills_plan_fixture")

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

local function test_price_total_and_age()
    local Plan = F.plan()
    local db = world()
    local STEP_P = F.step("Blacksmithing", "Bars A", 900, 100, 200, { { id = 100, n = 2 }, { id = 101, n = 1 }, { id = 102, n = 3 } })
    local res = F.build(db, nil, { STEP_P }, {
        [100] = { unit = 50, seen = 399900 },
        [101] = { unit = 10, seen = 140799 },
    }, { p1(10) }, { now = 400000 })

    assert(#res.buy == 2)
    assert(res.buy[1].item == 100)
    assert(res.buy[1].count == 20)
    assert(res.buy[1].unit == 50)
    assert(res.buy[1].total == 1000)
    assert(res.buy[1].seen == 399900)
    assert(res.buy[1].age == 100)
    assert(res.buy[1].old == false)
    assert(res.buy[2].item == 101)
    assert(res.buy[2].count == 10)
    assert(res.buy[2].unit == 10)
    assert(res.buy[2].total == 100)
    assert(res.buy[2].seen == 140799)
    assert(res.buy[2].age == 259201)
    assert(res.buy[2].old == true)
    assert(F.same(res.unpriced, { { item = 102, count = 30 } }))
    -- The aged quote is too stale to trust, so only fresh totals count.
    assert(res.buyTotal == 1000)
    assert(res.leftOut == 2)
    assert(res.oldestPrice == 140799)
end

local function test_price_age_boundary()
    local Plan = F.plan()
    local db = world()
    local STEP_P = F.step("Blacksmithing", "Bars A", 900, 100, 200, { { id = 100, n = 2 }, { id = 101, n = 1 }, { id = 102, n = 3 } })
    local res = F.build(db, nil, { STEP_P }, {
        [100] = { unit = 50, seen = 140800 },
        [101] = { unit = 1, seen = 140800 },
        [102] = { unit = 1, seen = 140800 },
    }, { p1(10) }, { now = 400000 })

    for i = 1, 3 do
        assert(res.buy[i].age == 259200)
        assert(res.buy[i].old == false)
    end
    -- Three days old exactly still counts as fresh.
    assert(res.buyTotal == 1040)
    assert(res.leftOut == 0)
    assert(#res.unpriced == 0)
end

local function test_no_now_means_no_old()
    local Plan = F.plan()
    local db = world()
    local STEP_P = F.step("Blacksmithing", "Bars A", 900, 100, 200, { { id = 100, n = 2 }, { id = 101, n = 1 }, { id = 102, n = 3 } })
    local res = F.build(db, nil, { STEP_P }, {
        [100] = { unit = 50, seen = 1 },
        [101] = { unit = 1 },
        [102] = { unit = 2, seen = 5 },
    }, { p1(10) })

    for i = 1, 3 do
        assert(res.buy[i].age == nil)
        assert(res.buy[i].old == false)
    end
    assert(res.buyTotal == 1070)
    assert(res.leftOut == 0)
    -- Entries without a stamp cannot anchor the oldest price.
    assert(res.oldestPrice == 1)
end

local function test_bad_price_answers()
    local Plan = F.plan()
    local db = world()
    local STEP_P = F.step("Blacksmithing", "Bars A", 900, 100, 200, { { id = 100, n = 2 }, { id = 101, n = 1 }, { id = 102, n = 3 } })
    local ok, res = pcall(F.build, db, nil, { STEP_P }, nil, { p1(10) }, {
        price = function(item)
            if item == 100 then
                return "x"
            elseif item == 101 then
                return { unit = 0, seen = 1 }
            end
            error("boom")
        end,
    })
    assert(ok == true)
    assert(#res.buy == 0)
    assert(#res.unpriced == 3)
    assert(res.unpriced[1].item == 100 and res.unpriced[1].count == 20)
    assert(res.unpriced[2].item == 101 and res.unpriced[2].count == 10)
    assert(res.unpriced[3].item == 102 and res.unpriced[3].count == 30)
    assert(res.buyTotal == 0)
    assert(res.leftOut == 3)
    assert(res.priceMissing == false)

    local ok2, res2 = pcall(F.build, db, nil, { STEP_P }, nil, { p1(10) }, { price = false })
    assert(ok2 == true)
    assert(res2.priceMissing == true)
    assert(#res2.unpriced == 3)
end

local function test_same_input_same_output()
    local Plan = F.plan()
    local db, bags = world()
    F.hold(bags, "G3", "bags", 100, 39)
    local steps = { STEP_BS, STEP_EN }
    local picks = { p1(20), p2(4) }
    -- Snapshot before planning so the run itself can be checked for writes.
    local before = F.copy(db)

    local bagsA = F.copy(bags)
    local first = F.build(db, bagsA, steps, nil, picks)
    local bagsB = F.copy(bags)
    local second = F.build(db, bagsB, steps, nil, picks)

    assert(F.same(first, second) == true)
    -- Saved character data must survive planning untouched.
    assert(F.same(db, before) == true)
end

return {
    test_price_total_and_age = test_price_total_and_age,
    test_price_age_boundary = test_price_age_boundary,
    test_no_now_means_no_old = test_no_now_means_no_old,
    test_bad_price_answers = test_bad_price_answers,
    test_same_input_same_output = test_same_input_same_output,
}
