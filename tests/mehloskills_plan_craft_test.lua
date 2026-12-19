local ns = ...

local fixture = loadfile("tests/mehloskills_plan_fixture.lua")
assert(fixture, "cannot load plan fixture")
local F = fixture()

_ = ns

local SMELT = F.recipe(7, "Smelt Bronze", true, 2841,
    { { id = 2840, qty = 1 }, { id = 3576, qty = 1 } }, { makes = 2 })

local function world()
    local db = {}
    F.char(db, "G1", "Mehl", "Oc")
    F.prof(db, "G1", "Blacksmithing", 100, 300, nil)
    F.char(db, "G2", "Mehl", "Oa")
    F.prof(db, "G2", "Mining", 100, 300, { SMELT })
    F.char(db, "G3", "Mehl", "Ot")
    F.prof(db, "G3", "Tailoring", 100, 300, nil)
    return db, F.bagsDB()
end

local STEP_BARS = F.step("Blacksmithing", "Bracers", 2868, 100, 200, { { id = 2841, n = 3 } })

local function p1(levels)
    return { guid = "G1", profession = "Blacksmithing", levels = levels }
end

local function p3(levels)
    return { guid = "G3", profession = "Tailoring", levels = levels }
end

local tests = {}

tests.intermediate_made_by_other = function(_, assert_eq)
    local db, bags = world()
    F.hold(bags, "G2", "bags", 2840, 20)
    F.hold(bags, "G2", "bags", 3576, 20)
    local res = F.build(db, bags, { STEP_BARS }, nil, { p1(5) })

    assert_eq(#res.craft, 1, "one craft planned")
    local c = res.craft[1]
    assert_eq(c.guid, "G2", "craft maker guid")
    assert_eq(c.name, "Mehl Oa", "craft maker name")
    assert_eq(c.recipe, "Smelt Bronze", "craft recipe")
    assert_eq(c.recipeID, 7, "craft recipe id")
    assert_eq(c.out, 2841, "craft output")
    assert_eq(c.crafts, 8, "eight crafts make sixteen bars")
    assert_eq(c.makes, 2, "craft yield per craft")
    assert_eq(c.forGuid, "G1", "craft requester guid")
    assert_eq(c.forName, "Mehl Oc", "craft requester name")
    assert_eq(c.count, 15, "craft units requested")
    assert_eq(#res.sendNow, 0, "nothing on hand to move")
    assert_eq(#res.sendAfter, 1, "one shipment after crafting")
    local sa = res.sendAfter[1]
    assert_eq(sa.from, "G2", "sendAfter from")
    assert_eq(sa.fromName, "Mehl Oa", "sendAfter from name")
    assert_eq(sa.to, "G1", "sendAfter to")
    assert_eq(sa.toName, "Mehl Oc", "sendAfter to name")
    assert_eq(sa.item, 2841, "sendAfter item")
    assert_eq(sa.count, 15, "sendAfter count")
    assert_eq(sa.place, "bags", "sendAfter place")
    assert_eq(sa.seen, nil, "sendAfter carries no stamp")
    local need = res.picks[1].steps[1].needs[1]
    assert_eq(need.item, 2841, "need item")
    assert_eq(need.need, 15, "need amount")
    assert_eq(need.short, 15, "need short before crafting")
    assert_eq(need.crafted, 15, "need covered by the craft")
    assert_eq(#res.buy, 0, "nothing to buy")
    assert_eq(#res.unpriced, 0, "nothing unpriced")

    local db2, bags2 = world()
    F.hold(bags2, "G2", "bags", 2840, 20)
    local res2 = F.build(db2, bags2, { STEP_BARS }, nil, { p1(5) })
    assert_eq(#res2.craft, 1, "craft still planned with half the mats")
    assert_eq(res2.craft[1].crafts, 8, "craft count unchanged")
    assert_eq(F.same(res2.unpriced, { { item = 3576, count = 8 } }), true, "tin shortfall unpriced")
end

tests.maker_is_the_crafter = function(_, assert_eq)
    local db, bags = world()
    F.prof(db, "G1", "Blacksmithing", 100, 300, { SMELT })
    F.hold(bags, "G1", "bags", 2840, 20)
    F.hold(bags, "G1", "bags", 3576, 20)
    local res = F.build(db, bags, { STEP_BARS }, nil, { p1(1) })

    assert_eq(#res.craft, 1, "one craft planned")
    local c = res.craft[1]
    assert_eq(c.guid, "G1", "maker is the requester")
    assert_eq(c.forGuid, "G1", "for guid matches maker")
    assert_eq(c.crafts, 2, "two crafts cover three bars")
    assert_eq(c.count, 3, "three units requested")
    assert_eq(c.makes, 2, "yield per craft")
    assert_eq(#res.sendNow, 0, "no cross character move")
    assert_eq(#res.sendAfter, 0, "no deferred move")
    local need = res.picks[1].steps[1].needs[1]
    assert_eq(need.short, 3, "short before crafting")
    assert_eq(need.crafted, 3, "covered by own craft")
    assert_eq(#res.unpriced, 0, "nothing unpriced")
end

tests.surplus_serves_next_pick = function(_, assert_eq)
    local db, bags = world()
    F.hold(bags, "G2", "bags", 2840, 20)
    F.hold(bags, "G2", "bags", 3576, 20)
    local steps = {
        STEP_BARS,
        F.step("Tailoring", "Cloak", 5000, 100, 200, { { id = 2841, n = 1 } }),
    }
    local res = F.build(db, bags, steps, nil, { p1(1), p3(1) })

    assert_eq(#res.craft, 1, "one shared craft")
    assert_eq(res.craft[1].crafts, 2, "two crafts make four bars")
    assert_eq(res.craft[1].count, 3, "three units cover both picks")
    assert_eq(#res.sendAfter, 2, "two deferred shipments")
    local a1 = res.sendAfter[1]
    assert_eq(a1.from, "G2", "first shipment from")
    assert_eq(a1.to, "G1", "first shipment to")
    assert_eq(a1.item, 2841, "first shipment item")
    assert_eq(a1.count, 3, "first shipment count")
    local a2 = res.sendAfter[2]
    assert_eq(a2.from, "G2", "second shipment from")
    assert_eq(a2.to, "G3", "second shipment to")
    assert_eq(a2.item, 2841, "second shipment item")
    assert_eq(a2.count, 1, "second shipment takes the surplus")
    local need = res.picks[2].steps[1].needs[1]
    assert_eq(need.short, 0, "surplus after crafting is not a shortage")
    assert_eq(need.crafted, 0, "tailor craft covers nothing itself")
    assert_eq(#res.unpriced, 0, "nothing unpriced")
end

tests.craft_loop_cut = function(_, assert_eq)
    local db = {}
    F.char(db, "G1", "Mehl", "Oc")
    F.prof(db, "G1", "Blacksmithing", 100, 300, nil)
    F.char(db, "G2", "Mehl", "Oa")
    F.prof(db, "G2", "Mining", 100, 300, {
        F.recipe(1, "Make A", true, 900, { { id = 901, qty = 1 } }, nil),
        F.recipe(2, "Make B", true, 901, { { id = 900, qty = 1 } }, nil),
    })
    local steps = { F.step("Blacksmithing", "Use A", 5, 100, 200, { { id = 900, n = 1 } }) }
    local ok, res = pcall(F.build, db, nil, steps, nil, { p1(1) })
    assert_eq(ok, true, "build survives the reagent loop")

    assert_eq(F.same(res.loops, { 900 }), true, "loop cut at item 900")
    assert_eq(#res.craft, 2, "two crafts in the chain")
    assert_eq(res.craft[1].out, 901, "inner craft listed first")
    assert_eq(res.craft[2].out, 900, "outer craft listed last")
    assert_eq(F.same(res.unpriced, { { item = 900, count = 1 } }), true, "root shortage unpriced")
end

tests.bad_maker_data_ignored = function(_, assert_eq)
    local db, bags = world()
    F.prof(db, "G2", "Mining", 100, 300, {
        F.recipe(7, "Self", true, 2841, { { id = 2841, qty = 1 } }, nil),
        F.recipe(8, "Unlearned", false, 2841, { { id = 2840, qty = 1 } }, nil),
        F.recipe(9, "No Mats", true, 2841, nil, nil),
    })
    db.characters.G4 = { name = "Bad", professions = { Alchemy = { recipes = "x" } } }
    db.characters.G5 = "x"
    local ok, res = pcall(F.build, db, bags, { STEP_BARS }, nil, { p1(1) })
    assert_eq(ok, true, "build survives damaged maker data")

    assert_eq(#res.craft, 0, "broken recipes plan nothing")
    assert_eq(#res.sendAfter, 0, "nothing ships without a craft")
    assert_eq(F.same(res.unpriced, { { item = 2841, count = 3 } }), true, "bars remain unpriced")
    local need = res.picks[1].steps[1].needs[1]
    assert_eq(need.crafted, 0, "no craft covers the need")
end

return tests
