local ns = ...

-- FishPlanPrep turns the saved character into cooking prep steps and
-- extra model fields. The module does not exist yet, so every test
-- fails until MehloSkills/FishPlanPrep.lua lands.

-- A fresh module and namespace per test so module state stays clean.
-- The loader loads FishPlanData, then FishPlanPrep, then FishPlan so
-- FishPlan can call into Prep.
local function loadPrep()
    local ns2 = {}
    for _, file in ipairs({
        "MehloSkills/FishPlanData.lua",
        "MehloSkills/FishPlanPrep.lua",
        "MehloSkills/FishPlan.lua",
    }) do
        local chunk = loadfile(file)
        assert(chunk, "cannot load " .. file)
        chunk("MehloSkills", ns2)
    end
    assert(type(ns2.FishPlanPrep) == "table", "FishPlanPrep.lua did not define ns.FishPlanPrep")
    assert(type(ns2.FishPlanPrep.Build) == "function", "ns.FishPlanPrep.Build is not a function")
    return ns2, ns2.FishPlan, ns2.FishPlanPrep
end

-- One saved character record for a Horde Orc in Thunder Bluff at level
-- 20. Fishing and Cooking carry the given skill and cap; Cooking knows
-- one learned recipe (Longjaw, out 4592, trivial 130). The counts and
-- price helpers are fixed stubs so any cost math the module does has
-- stable inputs. The extra table, when given, copies its keys over the
-- top level of the context so a test can override record, live,
-- catches and anything else it needs.
local function ctxFor(fishing, fishingMax, cooking, cookingMax, extra)
    local ctx = {
        guid = "Player-1",
        record = {
            name = "Oc",
            level = 20,
            zone = "Thunder Bluff",
            faction = "Horde",
            professions = {
                Fishing = { skill = fishing, max = fishingMax },
                Cooking = {
                    skill = cooking,
                    max = cookingMax,
                    recipes = {
                        { name = "Longjaw", recipeID = 1, out = 4592, r = { { 6289, 1 } }, trivial = 130, learned = true },
                    },
                },
            },
        },
        counts = function(id) return ({ [6289] = 21, [6308] = 5, [6291] = 2 })[id] or 0 end,
        price = function(id) return ({ [6289] = 10 })[id] end,
    }
    if type(extra) == "table" then
        for k, v in pairs(extra) do
            ctx[k] = v
        end
    end
    return ctx
end

local tests = {}

function tests.CookStep(_, assert_eq)
    local ns2, FishPlan = loadPrep()
    local model = FishPlan.Build(ctxFor(34, 75, 53, 150))
    local prep = model.prep
    assert_eq(#prep.steps, 2, "exactly 2 prep steps")
    assert_eq(prep.steps[1],
        "Cook 21 Raw Longjaw Mud Snapper from the bags: about 19 points, Cooking about 72 (estimate, not promised).",
        "first step is the longjaw cook")
    assert_eq(prep.steps[2],
        "Learn Expert Cooking before Cooking reaches 150 (needs Cooking 125 and the Expert Cookbook).",
        "second step is the expert rank")
end

function tests.CookStepStopsAtTheBandEnd(_, assert_eq)
    local ns2, FishPlan = loadPrep()
    local model = FishPlan.Build(ctxFor(34, 75, 99, 150))
    local prep = model.prep
    assert_eq(prep.steps[1],
        "Cook 2 Raw Longjaw Mud Snapper from the bags: about 1 points, Cooking about 100 (estimate, not promised).",
        "cook step stops at the end of the 50-100 Longjaw band")
end

function tests.JourneymanStep(_, assert_eq)
    local ns2, FishPlan = loadPrep()
    local model = FishPlan.Build(ctxFor(34, 75, 53, 75))
    local prep = model.prep
    assert_eq(prep.steps[2],
        "Learn Journeyman Cooking before Cooking reaches 75 (needs Cooking 50).",
        "second step is the journeyman rank")
    -- steps[1] should begin with "Cook 21 Raw Longjaw"
    local s1 = prep.steps[1]
    assert(s1:sub(1, #"Cook 21 Raw Longjaw") == "Cook 21 Raw Longjaw",
        "first step begins with Cook 21 Raw Longjaw")
end

function tests.BuyStep(_, assert_eq)
    local ns2, FishPlan = loadPrep()
    local ctx = ctxFor(34, 225, 100, 150)
    -- Remove all known recipes so the catfish recipe appears as a buy step.
    ctx.record.professions.Cooking.recipes = {}
    local model = FishPlan.Build(ctx)
    local prep = model.prep
    assert_eq(#prep.steps, 3, "buy, cook and rank steps")
    assert_eq(prep.steps[1],
        "Buy the Bristle Whisker Catfish recipe from Naal Mistrunner in Thunder Bluff.",
        "first step is the buy step")
    assert_eq(prep.steps[2],
        "Cook 5 Raw Bristle Whisker Catfish from the bags: about 4 points, Cooking about 104 (estimate, not promised).",
        "second step is the catfish cook")
end

function tests.NoFishInBags(_, assert_eq)
    local ns2, FishPlan = loadPrep()
    local ctx = ctxFor(34, 75, 53, 150)
    ctx.counts = function() return 0 end
    local model = FishPlan.Build(ctx)
    local prep = model.prep
    assert_eq(#prep.steps, 2, "no-fish step and rank step")
    assert_eq(prep.steps[1],
        "No Raw Longjaw Mud Snapper in the bags: fish first.",
        "single step is the no-fish-in-bags message")
end

function tests.BagsUnknown(_, assert_eq)
    local ns2, FishPlan = loadPrep()
    local ctx = ctxFor(34, 75, 53, 150)
    ctx.counts = nil
    local model = FishPlan.Build(ctx)
    local prep = model.prep
    assert_eq(#prep.steps, 2, "bags-unknown step and rank step")
    assert_eq(prep.steps[1],
        "Bags are not recorded for this character, so the fish on hand are unknown.",
        "single step is the bags-unknown message")
end

function tests.CapStep(_, assert_eq)
    local ns2, FishPlan = loadPrep()
    -- Cooking 75 at cap 75
    local model = FishPlan.Build(ctxFor(34, 75, 75, 75))
    local prep = model.prep
    assert_eq(#prep.steps, 1, "exactly 1 prep step at cooking 75 cap 75")
    assert_eq(prep.steps[1],
        "Cooking is at its cap of 75: learn Journeyman Cooking (needs Cooking 50).",
        "step is the journeyman cap message")
    -- Cooking 225 at cap 225
    local model2 = FishPlan.Build(ctxFor(34, 225, 225, 225))
    local prep2 = model2.prep
    assert_eq(#prep2.steps, 1, "exactly 1 prep step at cooking 225 cap 225")
    assert_eq(prep2.steps[1],
        "Cooking is at its cap of 225: the next rank is unknown.",
        "step is the unknown-next-rank message")
end

function tests.WhereCooks(_, assert_eq)
    local ns2, FishPlan = loadPrep()
    local model = FishPlan.Build(ctxFor(34, 75, 53, 75))
    assert_eq(model.prep.whereCooks,
        "Where Oc cooks (a fire or an inn) is not stated by any source here: unknown",
        "whereCooks is the unknown message")
end

function tests.NoCooking(_, assert_eq)
    local ns2, FishPlan = loadPrep()
    local ctx = ctxFor(34, 75, 53, 150)
    ctx.record.professions.Cooking = nil
    local model = FishPlan.Build(ctx)
    assert_eq(model.prep, nil, "prep is nil when cooking is absent")
    assert(model.more ~= nil, "more is still built when cooking is absent")
end

function tests.CostLine(_, assert_eq)
    local ns2, FishPlan = loadPrep()
    local model = FishPlan.Build(ctxFor(34, 75, 53, 150))
    local cost = model.more.cost
    assert_eq(cost.fish, "longjaw", "cost.fish is longjaw")
    assert_eq(cost.from, 53, "cost.from is 53")
    assert_eq(cost.to, 100, "cost.to is 100")
    assert_eq(cost.crafts, 52, "cost.crafts is 52")
    assert_eq(cost.unit, 10, "cost.unit is 10")
    assert_eq(cost.total, 520, "cost.total is 520")
    -- With nil price
    local ctx2 = ctxFor(34, 75, 53, 150)
    ctx2.price = function() return nil end
    local model2 = FishPlan.Build(ctx2)
    local cost2 = model2.more.cost
    assert_eq(cost2.crafts, 52, "cost.crafts is still 52 with nil price")
    assert_eq(cost2.unit, nil, "cost.unit is nil when price is nil")
    assert_eq(cost2.total, nil, "cost.total is nil when price is nil")
    -- Catfish band
    local model3 = FishPlan.Build(ctxFor(34, 225, 100, 150))
    local cost3 = model3.more.cost
    assert_eq(cost3.crafts, 55, "cost.crafts is 55 for catfish band")
    assert_eq(cost3.fish, "catfish", "cost.fish is catfish")
end

function tests.AfterRanks(_, assert_eq)
    local ns2, FishPlan = loadPrep()
    local model = FishPlan.Build(ctxFor(34, 75, 53, 75))
    local after = model.more.after
    assert_eq(#after, 3, "3 after ranks")
    assert_eq(after[1],
        "After Fishing 75: learn Journeyman Fishing (needs Fishing 50 and character level 10).",
        "first after rank is journeyman fishing")
    -- Live override for fishing 135 -> 225
    local model2 = FishPlan.Build(ctxFor(34, 225, 53, 75, {
        live = { Fishing = { skill = 135, max = 225 } },
    }))
    local after2 = model2.more.after
    assert_eq(#after2, 1, "1 after rank with fishing at 135 cap 225")
    -- It starts with "After Fishing 225: learn Artisan Fishing"
    assert(after2[1]:sub(1, #"After Fishing 225: learn Artisan Fishing")
        == "After Fishing 225: learn Artisan Fishing",
        "first after rank begins with After Fishing 225: learn Artisan Fishing")
end

function tests.StopRows(_, assert_eq)
    local ns2, FishPlan = loadPrep()
    local model = FishPlan.Build(ctxFor(34, 75, 53, 75))
    local stops = model.more.stops
    assert_eq(#stops, 6, "6 stops total")
    assert_eq(stops[1].id, "durotar", "stop 1 is durotar")
    assert_eq(stops[1].status, "guide stop", "stop 1 status is guide stop")
    assert_eq(stops[1].sharesTag, "Classic share", "stop 1 sharesTag is Classic share")
    assert_eq(stops[1].shares[1].fish, "slitherskin", "stop 1 first share fish is slitherskin")
    assert_eq(stops[1].shares[1].pct, 59.7, "stop 1 first share pct is 59.7")
    assert_eq(stops[3].shares, nil, "stop 3 shares is nil")
    assert_eq(stops[3].sharesTag, "unknown", "stop 3 sharesTag is unknown")
    assert_eq(stops[4].status, "alternate stop", "stop 4 status is alternate stop")
    assert_eq(stops[6].id, "barrens", "stop 6 is barrens")
    assert_eq(stops[6].status, "candidate, not verified", "stop 6 status is candidate, not verified")
end

function tests.OwnShares(_, assert_eq)
    local ns2, FishPlan = loadPrep()
    -- With catches above MIN_SAMPLE (30)
    local model = FishPlan.Build(ctxFor(34, 75, 53, 75, {
        catches = { Durotar = { [6303] = { count = 45 }, [6289] = { count = 15 } } },
    }))
    local stops = model.more.stops
    assert_eq(stops[1].sharesTag, "your data", "sharesTag is your data with enough catches")
    assert_eq(stops[1].shares[1].fish, "slitherskin", "first share is slitherskin")
    assert_eq(stops[1].shares[1].pct, 75, "first share pct is 75")
    assert_eq(stops[1].shares[2].fish, "longjaw", "second share is longjaw")
    assert_eq(stops[1].shares[2].pct, 25, "second share pct is 25")
    assert_eq(stops[1].status, "verified by your catches", "status is verified by your catches")

    -- Below MIN_SAMPLE (30)
    local model2 = FishPlan.Build(ctxFor(34, 75, 53, 75, {
        catches = { Durotar = { [6303] = { count = 10 }, [6289] = { count = 5 } } },
    }))
    local stops2 = model2.more.stops
    assert_eq(stops2[1].sharesTag, "Classic share", "sharesTag stays Classic share below MIN_SAMPLE")
    assert_eq(stops2[1].shares[1].pct, 59.7, "shares[1].pct is 59.7 below MIN_SAMPLE")
    assert_eq(stops2[1].status, "verified by your catches", "status is still verified by your catches below MIN_SAMPLE")

    -- Candidate stop (Barrens) with catches
    local model3 = FishPlan.Build(ctxFor(34, 225, 53, 75, {
        catches = { ["The Barrens"] = { [6289] = { count = 40 } } },
    }))
    -- Find the barrens stop
    local barrensStop = nil
    for _, s in ipairs(model3.more.stops) do
        if s.id == "barrens" then barrensStop = s break end
    end
    assert_eq(barrensStop.status, "verified by your catches",
        "candidate stop with catches has status verified by your catches")
end

function tests.DirectCall(_, assert_eq)
    local ns2, FishPlan, FishPlanPrep = loadPrep()
    local ctx = ctxFor(34, 75, 53, 150)
    local model = FishPlan.Build(ctx)
    local prep, more = FishPlanPrep.Build(ctx, model)
    assert_eq(prep.steps[1], model.prep.steps[1],
        "direct call returns same first step text")
    assert_eq(more.cost.crafts, model.more.cost.crafts,
        "direct call returns same crafts")
end

return tests