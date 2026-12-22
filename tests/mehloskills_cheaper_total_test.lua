-- Tests for the joint "cheaper way" total: PlanModel.Build sets
-- model.cheaperTotal (a number, false, or nil) and PlanRight.Rows draws
-- one note row from it. The tests run the real PlanModel and PlanRight
-- against stubbed PlanPicks, Plan and Stock, plus the real CheapestWay.

local ns = ...
local tests = {}

-- Load the modules under test into a fresh namespace, in dependency
-- order, the way the game loads them into one shared table.
local FILES = {
    "MehloSkills/ProfFormat.lua",
    "MehloSkills/CheapestWay.lua",
    "MehloSkills/PlanModel.lua",
    "MehloSkills/PlanRight.lua",
    "MehloSkills/PlanTips.lua",
    "MehloSkills/PlanLeft.lua",
}

local function loadAll()
    local ns2 = {}
    for _, file in ipairs(FILES) do
        local chunk = loadfile(file)
        assert(chunk, "cannot load " .. file)
        chunk("MehloSkills", ns2)
    end
    return ns2
end

-- Run the planner over hand built picks and hand back the model, the
-- cheaper-way note text (or nil) and the namespace. `picks` is a list of
-- planned picks, `skills` the skills database, `price` a map of item id
-- to unit price, `heldByGuid` a map of guid to held item counts.
local function run(picks, skills, price, heldByGuid)
    local ns2 = loadAll()

    ns2.PlanPicks = { Active = function()
        local active = {}
        for _, p in ipairs(picks) do
            active[#active + 1] = {
                guid = p.guid, profession = p.profession, goal = 100 }
        end
        return active
    end }

    ns2.Plan = { Build = function()
        return {
            picks = picks, sendNow = {}, sendAfter = {}, craft = {},
            buy = {}, unpriced = {}, learn = {}, contested = {},
            buyTotal = 0, leftOut = 0, banksUnrecorded = {},
            undated = {}, banksKnown = true,
        }
    end }

    ns2.Stock = {
        Get = function(bags) return bags end,
        Held = function(index, guid)
            local copy = {}
            for k, v in pairs(index[guid] or {}) do copy[k] = v end
            return copy
        end,
    }

    local oldBuy = _G.MehloMarket_BuyPriceFor
    local oldSale = _G.MehloMarket_SaleValueFor
    _G.MehloMarket_BuyPriceFor = function(id)
        if price[id] then return { unit = price[id] } end
        return nil
    end
    _G.MehloMarket_SaleValueFor = function() return nil end

    local model = ns2.PlanModel.Build(ns2.PlanModel.Context({
        skills = skills, bags = heldByGuid, settings = {},
        loggedGuid = "G1" }))

    _G.MehloMarket_BuyPriceFor = oldBuy
    _G.MehloMarket_SaleValueFor = oldSale

    local rows = ns2.PlanRight.Rows(model, {
        skills = skills, now = 1000000,
        itemName = function() return "item" end })

    local note = nil
    for _, row in ipairs(rows) do
        if row.style == "note"
            and string.find(row.left or "", "The cheaper way is shown below", 1, true) then
            note = row.left
        end
    end

    return model, note, ns2
end

-- Fixtures.

-- The alternative recipe every fixture knows: one Vest from one item 1.
local function vest()
    return { name = "Vest", learned = true, diff = 0, out = 9, makes = 1,
        r = { { id = 1, qty = 1 } } }
end

-- A skills database from a list of { guid, profession } pairs; both
-- professions of the same guid merge into one character.
local function skillsFor(list)
    local skills = { characters = {} }
    for _, entry in ipairs(list) do
        local guid, prof = entry[1], entry[2]
        local char = skills.characters[guid]
        if char == nil then
            char = { professions = {} }
            skills.characters[guid] = char
        end
        char.professions[prof] = { recipes = { vest() } }
    end
    return skills
end

local function step(from, out, ...)
    return { from = from, to = from + 10, recipe = "s" .. from,
        out = out, makes = 1, needs = { ... } }
end

local function need(item, n)
    return { item = item, need = n }
end

local function pick(guid, prof, ...)
    return { ok = true, guid = guid, profession = prof,
        from = 80, target = 100, steps = { ... }, gaps = {} }
end

local function line(ns2, copper)
    return "The cheaper way is shown below. It spends "
        .. ns2.ProfFormat.Money(copper) .. " less overall."
end

-- 1. Two steps of one pick: the held stock covers one alternative, the
-- other buys, and the total counts the stock once.
function tests.two_steps_use_the_held_stock_once(_, assert_eq)
    local skills = skillsFor({ { "G1", "P" } })
    local picks = { pick("G1", "P",
        step(80, 180, need(2, 10)), step(90, 190, need(2, 10))) }
    local price = { [1] = 170, [2] = 1000 }
    local model, note, ns2 = run(picks, skills, price, { G1 = { [1] = 10 } })
    assert_eq(note, line(ns2, 18300), "note text")
    assert_eq(model.cheaperTotal, 18300, "cheaperTotal")
    assert_eq(model.alternatives[1][80].saveCopper, 10000, "step 80 save")
    assert_eq(model.alternatives[1][90].saveCopper, 10000, "step 90 save")
end

-- 2. Two professions of one character share one held stock, so the total
-- still counts the stock once.
function tests.two_professions_of_one_character_share_held_stock(_, assert_eq)
    local skills = skillsFor({ { "G1", "P" }, { "G1", "Q" } })
    local picks = { pick("G1", "P", step(80, 180, need(2, 10))),
        pick("G1", "Q", step(90, 190, need(2, 10))) }
    local price = { [1] = 170, [2] = 1000 }
    local model, note, ns2 = run(picks, skills, price, { G1 = { [1] = 10 } })
    assert_eq(note, line(ns2, 18300), "note text")
    assert_eq(model.cheaperTotal, 18300, "cheaperTotal")
    assert_eq(model.alternatives[1][80].saveCopper, 10000, "pick 1 step save")
    assert_eq(model.alternatives[2][90].saveCopper, 10000, "pick 2 step save")
end

-- 3. Held stock is per character, so two characters each buy their own
-- share and the total counts both.
function tests.two_characters_do_not_share_held_stock(_, assert_eq)
    local skills = skillsFor({ { "G1", "P" }, { "G2", "P" } })
    local picks = { pick("G1", "P", step(80, 180, need(2, 10))),
        pick("G2", "P", step(90, 190, need(2, 10))) }
    local price = { [1] = 170, [2] = 1000 }
    local model, note, ns2 = run(picks, skills, price,
        { G1 = { [1] = 10 }, G2 = { [1] = 10 } })
    assert_eq(note, line(ns2, 20000), "note text")
    assert_eq(model.cheaperTotal, 20000, "cheaperTotal")
end

-- 4. When taking everything together stops saving, the line hides; when
-- it costs more, the total is negative and the line still hides.
function tests.nothing_saved_together_hides_the_line(_, assert_eq)
    local skills = skillsFor({ { "G1", "P" } })
    local picks = { pick("G1", "P",
        step(80, 180, need(2, 10)), step(90, 190, need(2, 10))) }
    local held = { G1 = { [1] = 10 } }

    local price = { [1] = 2000, [2] = 1000 }
    local model, note, ns2 = run(picks, skills, price, held)
    assert_eq(note, nil, "no line at 2000")
    assert_eq(model.cheaperTotal, 0, "cheaperTotal at 2000")
    assert_eq(model.alternatives[1][80].saveCopper, 10000, "step 80 save")

    price = { [1] = 3000, [2] = 1000 }
    model, note, ns2 = run(picks, skills, price, held)
    assert_eq(note, nil, "no line at 3000")
    assert_eq(model.cheaperTotal, -10000, "cheaperTotal at 3000")
    _ = ns2
end

-- 5. A step whose alternative cannot be priced still has a total, but
-- the line is not shown, and the total is false.
function tests.a_total_that_cannot_be_priced_shows_no_line(_, assert_eq)
    local skills = skillsFor({ { "G1", "P" } })
    local picks = { pick("G1", "P",
        step(80, 180, need(2, 10)), step(90, 190, need(2, 10))) }
    local model, note, ns2 = run(picks, skills, { [2] = 1000 },
        { G1 = { [1] = 10 } })
    assert_eq(note, nil, "no total line")
    assert_eq(model.cheaperTotal, false, "cheaperTotal is false")
    assert_eq(model.alternatives[1][80].saveCopper, 10000, "step 80 save")
    assert_eq(model.alternatives[1][90].saveCopper, 10000, "step 90 save")
    _ = ns2
end

-- 6. A route step without a price for one reagent still takes what the
-- earlier alternatives left behind.
function tests.a_step_with_no_price_still_uses_what_the_alternative_left(_, assert_eq)
    local skills = skillsFor({ { "G1", "P" } })
    local picks = { pick("G1", "P",
        step(80, 180, need(3, 10), need(2, 10)),
        step(90, 190, need(3, 10), need(9999, 1)),
        step(100, 200, need(3, 10))) }
    local price = { [1] = 170, [2] = 1000, [3] = 170 }
    local model, note, ns2 = run(picks, skills, price, { G1 = { [3] = 10 } })
    assert_eq(model.cheaperTotal, 8300, "cheaperTotal")
    assert_eq(note, line(ns2, 8300), "note text")
end

-- 7. When the shared held stock leaves a step unpriced the whole total
-- cannot be priced and the line is not shown.
function tests.a_step_left_unpriced_by_the_shared_stock_shows_no_line(_, assert_eq)
    local skills = skillsFor({ { "G1", "P" }, { "G1", "Q" } })
    local picks = { pick("G1", "P", step(80, 180, need(8888, 10))),
        pick("G1", "Q", step(90, 190, need(8888, 10), need(2, 10))) }
    local price = { [1] = 170, [2] = 1000 }
    local model, note, ns2 = run(picks, skills, price,
        { G1 = { [8888] = 10 } })
    assert_eq(note, nil, "no total line")
    assert_eq(model.cheaperTotal, false, "cheaperTotal is false")
    _ = ns2
end

-- 8. With no alternative shown at all there is no total and no line.
function tests.no_shown_alternative_means_no_total(_, assert_eq)
    local skills = skillsFor({ { "G1", "P" } })
    local picks = { pick("G1", "P",
        step(80, 180, need(2, 10)), step(90, 190, need(2, 10))) }
    local model, note, ns2 = run(picks, skills,
        { [1] = 5000, [2] = 1000 }, {})
    assert_eq(note, nil, "no note row")
    assert_eq(model.cheaperTotal, nil, "cheaperTotal is nil")
    _ = ns2
end

-- 9. A damaged plan can hold a pick with no character; the build must not raise.
function tests.a_planned_pick_without_a_character_does_not_break_the_build(_, assert_eq)
    local skills = skillsFor({ { "G1", "P" } })
    local picks = { pick(nil, "P", step(80, 180, need(2, 10))) }
    local model, note = run(picks, skills, { [1] = 170, [2] = 1000 }, {})
    assert_eq(note, nil, "no note row")
    assert_eq(model.cheaperTotal, nil, "cheaperTotal is nil")
end

-- 10. A reached pick has no planner position, so the positions of later
-- picks shift; each step still shows its own cheaper way in the left pane.
function tests.each_step_shows_its_own_cheaper_way_after_a_reached_pick(_, assert_eq)
    local ns2 = loadAll()

    local skills = { characters = { G1 = { professions = {
        R = { recipes = {} },
        P = { recipes = { { name = "Vest", learned = true, diff = 0,
            out = 9, makes = 1, r = { { id = 1, qty = 1 } } } } },
        Q = { recipes = { { name = "Cap", learned = true, diff = 0,
            out = 8, makes = 1, r = { { id = 4, qty = 1 } } } } },
    } } } }

    local planned = { pick("G1", "P", step(80, 180, need(2, 10))),
        pick("G1", "Q", step(80, 190, need(2, 10))) }
    for _, p in ipairs(planned) do
        for _, s in ipairs(p.steps) do
            s.minCrafts = 10
            s.known = "yes"
            s.startsAt = 80
        end
    end

    ns2.PlanPicks = {
        Active = function()
            return { { guid = "G1", profession = "R", goal = 50 },
                { guid = "G1", profession = "P", goal = 100 },
                { guid = "G1", profession = "Q", goal = 100 } }
        end,
        SkillNow = function(_, _, profession)
            if profession == "R" then return 50 end
            return 80
        end,
    }

    ns2.Plan = { Build = function()
        return {
            picks = planned, sendNow = {}, sendAfter = {}, craft = {},
            buy = {}, unpriced = {}, learn = {}, contested = {},
            buyTotal = 0, leftOut = 0, banksUnrecorded = {},
            undated = {}, banksKnown = true,
        }
    end }

    ns2.Stock = {
        Get = function(bags) return bags end,
        Held = function(index, guid)
            local copy = {}
            for k, v in pairs(index[guid] or {}) do copy[k] = v end
            return copy
        end,
    }

    local oldBuy = _G.MehloMarket_BuyPriceFor
    local oldSale = _G.MehloMarket_SaleValueFor
    _G.MehloMarket_BuyPriceFor = function(id)
        local price = { [1] = 170, [2] = 1000, [4] = 170 }
        if price[id] then return { unit = price[id] } end
        return nil
    end
    _G.MehloMarket_SaleValueFor = function() return nil end

    local model = ns2.PlanModel.Build(ns2.PlanModel.Context({
        skills = skills, bags = {}, settings = {}, loggedGuid = "G1" }))

    local rows = ns2.PlanLeft.Rows(model, {
        skills = skills, now = 1000000,
        steps = function() return {} end,
        itemName = function() return "item" end })

    _G.MehloMarket_BuyPriceFor = oldBuy
    _G.MehloMarket_SaleValueFor = oldSale

    local list, current = {}, ""
    for _, row in ipairs(rows) do
        if row.check then current = row.check.profession end
        local at = string.find(row.left or "", "Cheaper: ", 1, true)
        if at then
            local from = at + string.len("Cheaper: ")
            local to = string.find(row.left, ", orange now.", from, true)
            list[#list + 1] = current .. "="
                .. string.sub(row.left, from, to - 1)
        end
    end

    assert_eq(table.concat(list, " "), "P=Vest Q=Cap",
        "each step shows its own cheaper way")
end

return tests
