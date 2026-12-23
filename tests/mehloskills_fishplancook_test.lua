local ns = ...

-- FishPlanPrep.Cooking turns the cooking skill, cap and known recipes
-- into a short ordered plan. FishPlanPrep.Shares turns the saved zone
-- catches into the share list shown next to a stop.

-- A fresh namespace per load so module state stays clean.
local function load()
    local ns2 = {}
    for _, file in ipairs({
        "MehloSkills/FishPlanData.lua",
        "MehloSkills/FishPlanPrep.lua",
    }) do
        local chunk = loadfile(file)
        assert(chunk, "cannot load " .. file)
        chunk("MehloSkills", ns2)
    end
    assert(type(ns2.FishPlanPrep) == "table", "FishPlanPrep.lua did not define ns.FishPlanPrep")
    return ns2, ns2.FishPlanPrep
end

-- ctx with a Cooking profession block; recipes is copied in verbatim.
local function ctxFor(recipes)
    return {
        record = {
            professions = {
                Cooking = { skill = 1, max = 75, recipes = recipes },
            },
        },
    }
end

local function join(list)
    return table.concat(list, "\n")
end

local tests = {}

function tests.AtCapWithSkill(_, assert_eq)
    local _, Prep = load()
    local ctx = ctxFor({ { out = 4593, learned = true } })
    local out = join(Prep.Cooking(ctx, { cooking = { skill = 150, max = 150 }, level = 20 }))
    assert_eq(out,
        "Buy the Expert Cookbook from Wulan in Shadowprey Village, Desolace (26.2, 69.8). You have the skill for it now. Without it Cooking stops at 150.\n" ..
        "Cook Catfish to 175. About 28 fish. Any campfire works.\n" ..
        "Then Mithril Head Trout to 225. Shankys in Orgrimmar (70.0, 29.4) sells that recipe.",
        "at cap 150 with the Cookbook rank known the plan skips buying the recipe")
end

function tests.BelowRankBuysRecipe(_, assert_eq)
    local _, Prep = load()
    local ctx = ctxFor({})
    local out = join(Prep.Cooking(ctx, { cooking = { skill = 110, max = 150 }, level = 20 }))
    assert_eq(out,
        "Buy the Catfish recipe from Naal Mistrunner in Thunder Bluff.\n" ..
        "Cook Catfish to 150. About 44 fish. Any campfire works.\n" ..
        "At Cooking 125, buy the Expert Cookbook from Wulan in Shadowprey Village, Desolace (26.2, 69.8). Without it Cooking stops at 150.\n" ..
        "Keep cooking Catfish to 175, then Mithril Head Trout to 225. Shankys in Orgrimmar (70.0, 29.4) sells that recipe.",
        "below the rank and without the recipe the plan buys both first")
end

function tests.ArtisanGate(_, assert_eq)
    local _, Prep = load()
    local ctx = ctxFor({ { out = 8364, learned = true } })
    local out = join(Prep.Cooking(ctx, { cooking = { skill = 210, max = 225 }, level = 40 }))
    assert_eq(out,
        "Cook Mithril Head Trout to 225. About 17 fish. Any campfire works.\n" ..
        "At Cooking 225, do Clamlette Surprise for Dirge Quikcleave in Gadgetzan (52.6, 28.1): 12 Giant Egg, 10 Zesty Clam Meat, 20 Alterac Swiss. Without it Cooking stops at 225.\n" ..
        "Then Redgill to 300. Kelsey Yance in Booty Bay (28.2, 74.4) sells that recipe.",
        "the Artisan quest is the gate past 225")
end

function tests.NoModelOrMaxed(_, assert_eq)
    local _, Prep = load()
    local ctx = ctxFor({})
    assert_eq(#Prep.Cooking(ctx, { cooking = { skill = 300, max = 300 }, level = 70 }), 0,
        "a maxed cook gets no plan lines")
    assert_eq(#Prep.Cooking(ctx, { level = 70 }), 0,
        "a model without cooking gets no plan lines")
end

function tests.BadRecordNoRecipeLine(_, assert_eq)
    local _, Prep = load()
    local ctx = { record = { professions = "bad" } }
    local ok, result = pcall(Prep.Cooking, ctx, { cooking = { skill = 60, max = 75 }, level = 20 })
    assert_eq(ok, true, "a bad professions field does not raise")
    local out = join(result)
    assert_eq(out:find("do not have", 1, true), nil, "no do-not-have line without recipes")
    assert_eq(out:find("recipe from", 1, true), nil, "no recipe-from line without recipes")
end

function tests.Shares(_, assert_eq)
    local _, Prep = load()
    local ns2 = select(2, load())
    local stop
    do
        local Data = ns2.FishPlanData
        for _, row in ipairs(Data.STOPS) do
            if row.id == "stonetalon" then stop = row end
        end
    end
    local big = Prep.Shares({ catches = {
        ["Stonetalon Mountains"] = {
            [6289] = { count = 57 },
            [6308] = { count = 110 },
            [6309] = { count = 3 },
            junk = 5,
        },
    } }, stop)
    assert_eq(big.mine, true, "170 own catches replace the stop's shares")
    assert_eq(#big.list, 2, "only the two known fish map back from item ids")
    assert_eq(big.chip, "your 170 catches", "the chip names the own catch total")

    local bare = Prep.Shares({}, stop)
    assert_eq(bare.mine, false, "no ctx means the stop's own shares")
    assert_eq(bare.chip, nil, "no ctx means no chip")
    assert_eq(bare.list, stop.fish, "no ctx means the stop's fish list itself")

    local small = Prep.Shares({ catches = {
        ["Stonetalon Mountains"] = { [6308] = { count = 1 } },
    } }, stop)
    assert_eq(small.chip, "your 1 catch: 100% and 0%", "one catch shows the sampled percentages")
end

return tests
