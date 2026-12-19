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

tests.same_bars_two_picks = function(_, assert_eq)
    local db, bags = world()
    F.hold(bags, "G3", "bags", 100, 39, nil)
    local res = F.build(db, bags, { STEP_BS, STEP_EN }, nil, { p1(20), p2(4) })

    -- One pool of 39 must serve both picks without being promised twice.
    assert_eq(#res.sendNow, 1, "one sendNow")
    local send = res.sendNow[1]
    assert_eq(send.from, "G3", "send from")
    assert_eq(send.fromName, "Mehl Ot", "send fromName")
    assert_eq(send.to, "G1", "send to")
    assert_eq(send.toName, "Mehl Oc", "send toName")
    assert_eq(send.item, 100, "send item")
    assert_eq(send.count, 39, "send count")
    assert_eq(send.place, "bags", "send place")
    assert_eq(send.seen, 1000, "send seen")
    assert_eq(#res.sendAfter, 0, "no sendAfter")

    local n1 = res.picks[1].steps[1].needs[1]
    assert_eq(n1.item, 100, "pick1 need item")
    assert_eq(n1.need, 40, "pick1 need amount")
    assert_eq(n1.short, 1, "pick1 short after shared stock")
    local n2 = res.picks[2].steps[1].needs[1]
    assert_eq(n2.item, 100, "pick2 need item")
    assert_eq(n2.need, 24, "pick2 need amount")
    assert_eq(n2.short, 24, "pick2 short once stock is spent")

    assert_eq(F.same(res.unpriced, { { item = 100, count = 25 } }), true, "unpriced leftover")
    assert_eq(res.leftOut, 1, "leftOut counts unpriced")
    assert_eq(res.buyTotal, 0, "no priced buys")
end

tests.own_stock_first = function(_, assert_eq)
    local db, bags = world()
    F.hold(bags, "G1", "bags", 100, 5, nil)
    F.hold(bags, "G1", "bank", 100, 5, nil)
    F.hold(bags, "G1", "mail", 100, 5, nil)
    F.hold(bags, "G2", "bags", 100, 100, nil)

    -- Own holdings across all places cover a small need with nothing sent.
    local res = F.build(db, bags, { STEP_BS }, nil, { p1(6) })
    assert_eq(#res.sendNow, 0, "small need sends nothing")
    assert_eq(res.picks[1].steps[1].needs[1].short, 0, "small need covered")

    -- A larger need pulls only the missing units from another character.
    local db2, bags2 = world()
    F.hold(bags2, "G1", "bags", 100, 5, nil)
    F.hold(bags2, "G1", "bank", 100, 5, nil)
    F.hold(bags2, "G1", "mail", 100, 5, nil)
    F.hold(bags2, "G2", "bags", 100, 100, nil)
    local res2 = F.build(db2, bags2, { STEP_BS }, nil, { p1(9) })
    assert_eq(#res2.sendNow, 1, "large need sends once")
    local send = res2.sendNow[1]
    assert_eq(send.from, "G2", "send from")
    assert_eq(send.to, "G1", "send to")
    assert_eq(send.item, 100, "send item")
    assert_eq(send.count, 3, "send count")
    assert_eq(send.place, "bags", "send place")
    assert_eq(res2.picks[1].steps[1].needs[1].short, 0, "large need covered")
end

tests.bound_not_sent = function(_, assert_eq)
    -- Soulbound stock can never move, so the whole shortage stays.
    local db, bags = world()
    F.hold(bags, "G3", "bags", 100, 50, { bound = true })
    local res = F.build(db, bags, { STEP_BS }, nil, { p1(5) })
    assert_eq(#res.sendNow, 0, "bound stock not sent")
    assert_eq(res.picks[1].steps[1].needs[1].short, 10, "bound stock leaves shortage")

    -- Unbound copies move while bound copies stay behind.
    local db2, bags2 = world()
    F.hold(bags2, "G3", "bags", 100, 6, nil)
    F.hold(bags2, "G3", "bags", 100, 4, { bound = true })
    local res2 = F.build(db2, bags2, { STEP_BS }, nil, { p1(5) })
    assert_eq(#res2.sendNow, 1, "unbound part sent")
    assert_eq(res2.sendNow[1].from, "G3", "unbound from")
    assert_eq(res2.sendNow[1].count, 6, "unbound count")
    assert_eq(res2.picks[1].steps[1].needs[1].short, 4, "bound part still short")

    -- A crafter spends its own bound copies first and shares only the rest.
    local db3, bags3 = world()
    F.hold(bags3, "G2", "bags", 100, 6, nil)
    F.hold(bags3, "G2", "bags", 100, 4, { bound = true })
    local res3 = F.build(db3, bags3, { STEP_BS, STEP_EN }, nil, { p2(1), p1(5) })
    assert_eq(res3.picks[1].steps[1].needs[1].short, 0, "G2 covered by own stock")
    assert_eq(#res3.sendNow, 1, "spare unbound sent onward")
    assert_eq(res3.sendNow[1].from, "G2", "spare from")
    assert_eq(res3.sendNow[1].to, "G1", "spare to")
    assert_eq(res3.sendNow[1].count, 4, "spare count")
    assert_eq(res3.picks[2].steps[1].needs[1].short, 6, "G1 still short")
end

tests.made_units_serve_later = function(_, assert_eq)
    local db, bags = world()
    local bars = { F.recipe(1, "Bars A", true, 900, nil, { makes = 2 }) }
    F.prof(db, "G1", "Blacksmithing", 100, 300, bars)
    F.hold(bags, "G1", "bags", 100, 20, nil)
    local steps = {
        STEP_BS,
        F.step("Engineering", "Uses Bars", 902, 100, 200, { { id = 900, n = 3 } }),
    }
    local res = F.build(db, bags, steps, nil, { p1(10), p2(5) })

    -- Output from an earlier pick covers a later pick without any send today.
    assert_eq(#res.sendNow, 0, "nothing moves today")
    assert_eq(#res.sendAfter, 1, "one future send")
    local send = res.sendAfter[1]
    assert_eq(send.from, "G1", "sendAfter from")
    assert_eq(send.fromName, "Mehl Oc", "sendAfter fromName")
    assert_eq(send.to, "G2", "sendAfter to")
    assert_eq(send.toName, "Mehl Oa", "sendAfter toName")
    assert_eq(send.item, 900, "sendAfter item")
    assert_eq(send.count, 15, "sendAfter count")
    assert_eq(send.place, "bags", "sendAfter place")
    assert_eq(send.seen, nil, "sendAfter undated")

    local n2 = res.picks[2].steps[1].needs[1]
    assert_eq(n2.item, 900, "pick2 reagent item")
    assert_eq(n2.need, 15, "pick2 reagent need")
    assert_eq(n2.short, 0, "pick2 covered by crafts")
    local n1 = res.picks[1].steps[1].needs[1]
    assert_eq(n1.item, 100, "pick1 reagent item")
    assert_eq(n1.need, 20, "pick1 reagent need")
    assert_eq(n1.short, 0, "pick1 covered by own stock")
    assert_eq(#res.unpriced, 0, "no unpriced shortage")
end

tests.stock_missing_and_damaged = function(_, assert_eq)
    -- A missing bags module means no stock facts at all.
    local db = world()
    local res = F.build(db, nil, { STEP_BS }, nil, { p1(5) })
    assert_eq(res.stockMissing, true, "missing bags flagged")
    assert_eq(#res.sendNow, 0, "missing bags sends nothing")
    assert_eq(F.same(res.unpriced, { { item = 100, count = 10 } }), true, "missing bags all short")

    -- Present stock turns the shortage into a send.
    local db2, bags2 = world()
    F.hold(bags2, "G3", "bags", 100, 10, nil)
    local res2 = F.build(db2, bags2, { STEP_BS }, nil, { p1(5) })
    assert_eq(res2.stockMissing, false, "present bags not flagged")
    assert_eq(#res2.sendNow, 1, "present stock sends")

    -- A stock value of the wrong type must not crash the build.
    local ok, res3 = pcall(F.build, db2, bags2, { STEP_BS }, nil, { p1(5) }, { stock = "x" })
    assert_eq(ok, true, "string stock does not error")
    assert_eq(res3.stockMissing, true, "string stock flagged missing")
    assert_eq(#res3.sendNow, 0, "string stock sends nothing")

    -- A stock table with wrong field types must not crash either.
    local ok4, res4 = pcall(F.build, db2, bags2, { STEP_BS }, nil, { p1(5) },
        { stock = { items = "x", known = 5 } })
    assert_eq(ok4, true, "damaged stock does not error")
    assert_eq(res4.stockMissing, false, "damaged stock still present")
    assert_eq(#res4.sendNow, 0, "damaged stock sends nothing")
end

return tests
