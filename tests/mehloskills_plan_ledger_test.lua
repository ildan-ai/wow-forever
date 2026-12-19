local ns = ...

local fixture = loadfile("tests/mehloskills_plan_fixture.lua")
assert(fixture, "cannot load plan fixture")
local F = fixture()

_ = ns

local tests = {}

-- Shared world: three characters, one crafting profession each.
local function world()
    local db = {}
    F.char(db, "G1", "Mehl", "Oc")
    F.prof(db, "G1", "Blacksmithing", 100, 300, nil)
    F.char(db, "G2", "Mehl", "Oa")
    F.prof(db, "G2", "Engineering", 100, 300, nil)
    F.char(db, "G3", "Mehl", "Ot")
    F.prof(db, "G3", "Tailoring", 100, 300, nil)
    return db, F.bagsDB()
end

local function pk(guid, prof, levels)
    return { guid = guid, profession = prof, levels = levels }
end

-- A character spends its own bound copies before its unbound stock.
tests.owner_spends_bound_first_partial = function(_, assert_eq)
    local db, bags = world()
    F.hold(bags, "G2", "bags", 100, 6, nil)
    F.hold(bags, "G2", "bags", 100, 4, { bound = true })
    local steps = {
        F.step("Engineering", "Small", 902, 100, 200, { { id = 100, n = 2 } }),
        F.step("Blacksmithing", "Bars A", 900, 100, 200, { { id = 100, n = 2 } }),
    }
    local res = F.build(db, bags, steps, nil, { pk("G2", "Engineering", 1), pk("G1", "Blacksmithing", 5) })

    -- G2 needs 2 for itself and spends its bound copies first.
    assert_eq(res.picks[1].steps[1].needs[1].short, 0, "own need covered by bound copies")
    assert_eq(#res.sendNow, 1, "one sendNow")
    assert_eq(res.sendNow[1].from, "G2", "send from")
    assert_eq(res.sendNow[1].to, "G1", "send to")
    assert_eq(res.sendNow[1].count, 6, "only unbound units are sent")
    -- G1 then needs 10 and only 6 arrive.
    local need = res.picks[2].steps[1].needs[1]
    assert_eq(need.need, 10, "second pick full need")
    assert_eq(need.short, 4, "second pick partial shortfall")
end

-- Units a character crafts for its own route are given out only once.
tests.made_units_given_out_once = function(_, assert_eq)
    local db, bags = world()
    F.prof(db, "G1", "Blacksmithing", 100, 300, { F.recipe(1, "Bars A", true, 900, nil, { makes = 2 }) })
    F.hold(bags, "G1", "bags", 100, 20, nil)
    local steps = {
        F.step("Blacksmithing", "Bars A", 900, 100, 110, { { id = 100, n = 2 } }),
        F.step("Blacksmithing", "Uses", 902, 110, 120, { { id = 900, n = 1 } }),
        F.step("Engineering", "Eng", 903, 100, 200, { { id = 900, n = 3 } }),
        F.step("Tailoring", "Tail", 904, 100, 200, { { id = 900, n = 3 } }),
    }
    local res = F.build(db, bags, steps, nil, {
        pk("G1", "Blacksmithing", 20),
        pk("G2", "Engineering", 2),
        pk("G3", "Tailoring", 2),
    })

    -- G1 makes 10 crafts * 2 = 20 of item 900, uses 10 itself, 10 are left.
    assert_eq(#res.picks[1].steps, 2, "first pick has two steps")
    local own = res.picks[1].steps[2].needs[1]
    assert_eq(own.item, 900, "own use item")
    assert_eq(own.need, 10, "own use need")
    assert_eq(own.short, 0, "own use covered by made units")
    assert_eq(#res.sendNow, 0, "nothing moves now, the maker crafts first")

    -- The 10 leftovers split between G2 (6) and G3 (6), so G3 falls 2 short.
    assert_eq(#res.sendAfter, 2, "two sends after crafting")
    assert_eq(res.sendAfter[1].from, "G1", "sendAfter from")
    assert_eq(res.sendAfter[1].to, "G2", "sendAfter to")
    assert_eq(res.sendAfter[1].count, 6, "G2 gets six")
    assert_eq(res.sendAfter[2].from, "G1", "second sendAfter from")
    assert_eq(res.sendAfter[2].to, "G3", "second sendAfter to")
    assert_eq(res.sendAfter[2].count, 4, "G3 gets only what is left")
    assert_eq(res.picks[2].steps[1].needs[1].short, 0, "G2 fully covered")
    local tail = res.picks[3].steps[1].needs[1]
    assert_eq(tail.need, 6, "G3 full need")
    assert_eq(tail.short, 2, "G3 shortfall")
    assert_eq(res.unpriced[1].item, 900, "unpriced item")
    assert_eq(res.unpriced[1].count, 2, "unpriced count")
end

-- Sends are sorted by item id, not by reagent order on the recipe.
tests.sends_sorted_by_item = function(_, assert_eq)
    local db, bags = world()
    F.hold(bags, "G2", "bags", 100, 5, nil)
    F.hold(bags, "G2", "bags", 200, 5, nil)
    local steps = {
        F.step("Blacksmithing", "Two", 900, 100, 200, { { id = 200, n = 1 }, { id = 100, n = 1 } }),
    }
    local res = F.build(db, bags, steps, nil, { pk("G1", "Blacksmithing", 5) })

    assert_eq(#res.sendNow, 2, "two sends")
    assert_eq(res.sendNow[1].item, 100, "lower item id first")
    assert_eq(res.sendNow[2].item, 200, "higher item id second")
    for i = 1, 2 do
        assert_eq(res.sendNow[i].from, "G2", "send " .. i .. " from")
        assert_eq(res.sendNow[i].to, "G1", "send " .. i .. " to")
        assert_eq(res.sendNow[i].count, 5, "send " .. i .. " count")
    end
end

-- Planned units from other characters are drawn on in guid order.
tests.others_in_guid_order = function(_, assert_eq)
    local db, bags = world()
    F.hold(bags, "G3", "bags", 900, 5, nil)
    local steps = {
        F.step("Engineering", "Make900", 900, 100, 105, { { id = 1, n = 1 } }),
        F.step("Blacksmithing", "Use900", 905, 100, 200, { { id = 900, n = 1 } }),
    }
    local res = F.build(db, bags, steps, nil, { pk("G2", "Engineering", 5), pk("G1", "Blacksmithing", 5) })

    -- G2's planned 5 come before G3's stock, so G3 is never tapped.
    assert_eq(#res.sendAfter, 1, "one sendAfter")
    assert_eq(res.sendAfter[1].from, "G2", "planned units come first")
    assert_eq(res.sendAfter[1].to, "G1", "sendAfter to")
    assert_eq(res.sendAfter[1].item, 900, "sendAfter item")
    assert_eq(res.sendAfter[1].count, 5, "sendAfter count")
    assert_eq(#res.sendNow, 0, "G3 stock untouched")
end

return tests
