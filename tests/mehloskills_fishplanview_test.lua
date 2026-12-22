local ns = ...

-- FishPlanView renders a FishPlan model into lines of text for the UI.
-- The module does not exist yet, so every test fails until
-- MehloSkills/FishPlanView.lua lands.

-- A fresh module and namespace per test so module state stays clean.
-- The loader loads FishPlanData, then FishPlanPrep, then FishPlanView,
-- then FishPlan so FishPlan can call into Prep and View can render.
local function loadView()
    local ns2 = {}
    for _, file in ipairs({
        "MehloSkills/FishPlanData.lua",
        "MehloSkills/FishPlanPrep.lua",
        "MehloSkills/FishPlanView.lua",
        "MehloSkills/FishPlan.lua",
    }) do
        local chunk = loadfile(file)
        assert(chunk, "cannot load " .. file)
        chunk("MehloSkills", ns2)
    end
    assert(type(ns2.FishPlanView) == "table", "FishPlanView.lua did not define ns.FishPlanView")
    return ns2.FishPlan, ns2.FishPlanView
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

-- Helper: extract the text field from each line table.
local function texts(lines)
    local out = {}
    for i = 1, #lines do
        out[i] = lines[i].text
    end
    return out
end

function tests.CollapsedLines(_, assert_eq)
    local FishPlan, View = loadView()
    local lines = View.Lines(FishPlan.Build(ctxFor(34, 75, 53, 150)), false)
    local t = texts(lines)
    assert_eq(#lines, 13, "collapsed view has 13 lines")
    assert_eq(t[1], "Oc, level 20, Thunder Bluff: Fishing 34 of 75, Cooking 53 of 150", "line 1 text")
    assert_eq(lines[1].kind, "head", "line 1 kind")
    assert_eq(t[2], "Fishing stop for Fishing 34: Durotar coast", "line 2 text")
    assert_eq(lines[2].kind, "hero", "line 2 kind")
    assert_eq(t[3], "Stand at: the coast next to Lau'Tiki, south of Sen'jin Village (spot unknown; Forever guide)", "line 3 text")
    assert_eq(t[4], "Done when: Fishing 75 (41 more points, about 40 catches; estimate from guide counts)", "line 4 text")
    assert_eq(t[5], "If a cast is refused (skill too low or no fish): the stop is wrong. Try the next row in More and the catch log will note it.", "line 5 text")
    assert_eq(t[6], "Durotar is level 1-10 (Classic ref); Oc is level 20, outside that range.", "line 6 text")
    assert_eq(t[7], "Cooking points here: Longjaw Mud Snapper (Classic ref share).", "line 7 text")
    assert_eq(t[8], "Not verified by a catch here yet.", "line 8 text")
    assert_eq(t[9], "Cooking prep (uses fish already in the bags; estimates)", "line 9 text")
    assert_eq(lines[9].kind, "head", "line 9 kind")
    assert_eq(t[10], "1. Cook 21 Raw Longjaw Mud Snapper from the bags: about 19 points, Cooking about 72 (estimate, not promised).", "line 10 text")
    assert_eq(lines[10].kind, "step", "line 10 kind")
    assert_eq(t[11], "2. Learn Expert Cooking before Cooking reaches 150 (needs Cooking 125 and the Expert Cookbook).", "line 11 text")
    assert_eq(lines[11].kind, "step", "line 11 kind")
    assert_eq(t[12], "Where Oc cooks (a fire or an inn) is not stated by any source here: unknown", "line 12 text")
    assert_eq(lines[12].kind, "unknown", "line 12 kind")
    assert_eq(t[13], "More: Barrens candidate, other stops, after 75 (3)", "line 13 text")
    assert_eq(lines[13].kind, "link", "line 13 kind")
end

function tests.VerifiedLine(_, assert_eq)
    local FishPlan, View = loadView()
    local ctx = ctxFor(34, 75, 53, 150, {
        catches = { Durotar = { [6303] = { count = 40 } } },
    })
    local lines = View.Lines(FishPlan.Build(ctx), false)
    assert_eq(lines[8].text, "Verified by your catch log.", "line 8 with catches")
end

function tests.LevelInside(_, assert_eq)
    local FishPlan, View = loadView()
    local lines = View.Lines(FishPlan.Build(ctxFor(80, 225, 53, 150)), false)
    assert_eq(lines[2].text, "Fishing stop for Fishing 80: Orgrimmar pond", "line 2 hero text")
    local line3 = lines[3].text
    assert(line3:sub(1, #"Stand at: the pond in the Valley of Honor") == "Stand at: the pond in the Valley of Honor",
        "line 3 begins with Stand at: the pond in the Valley of Honor")
    assert_eq(lines[6].text, "Orgrimmar is level 1-60 (city) (Classic ref); Oc is level 20, inside that range.", "line 6 level inside text")
end

function tests.LevelUnknown(_, assert_eq)
    local FishPlan, View = loadView()
    local lines = View.Lines(FishPlan.Build(ctxFor(210, 225, 124, 150)), false)
    assert_eq(lines[2].text, "Fishing stop for Fishing 210: Dustwallow Marsh swamp", "line 2 hero text")
    assert_eq(lines[3].text, "Stand at: unknown (no source names the spot)", "line 3 spot unknown")
    assert_eq(lines[4].text, "Done when: Fishing 225 (15 more points; catches per point unknown)", "line 4 done when")
    assert_eq(lines[6].text, "Dustwallow Marsh level: unknown.", "line 6 level unknown")
end

function tests.BringLine(_, assert_eq)
    local FishPlan, View = loadView()
    local lines = View.Lines(FishPlan.Build(ctxFor(135, 225, 124, 150)), false)
    assert_eq(lines[2].text, "Fishing stop for Fishing 135: Sun Rock Retreat pond", "line 2 hero for Sun Rock")
    assert_eq(lines[7].text, "Bring: 7 Nightcrawlers from Kulwia (2 are needed until Fishing 150)", "line 7 bring line")
end

function tests.NoCookFish(_, assert_eq)
    local FishPlan, View = loadView()
    -- Cooking 120 with no recipes: only catfish band applies, none of the Durotar fish.
    local ctx = ctxFor(34, 75, 120, 150)
    ctx.record.professions.Cooking.recipes = {}
    local lines = View.Lines(FishPlan.Build(ctx), false)
    assert_eq(lines[7].text, "Cooking points here: none from this stop's fish at Cooking 120.", "line 7 no cook fish")
end

function tests.LearnMode(_, assert_eq)
    local FishPlan, View = loadView()
    local lines = View.Lines(FishPlan.Build(ctxFor(75, 75, 53, 75)), false)
    assert_eq(lines[2].text, "Fishing is at its cap of 75: learn Journeyman Fishing.", "line 2 learn mode text")
    assert_eq(lines[2].kind, "hero", "line 2 kind is hero")
    assert_eq(lines[3].text, "Needs: Fishing 50 and character level 10.", "line 3 needs text")
end

function tests.NoPrep(_, assert_eq)
    local FishPlan, View = loadView()
    local ctx = ctxFor(34, 75, 53, 150)
    ctx.record.professions.Cooking = nil
    local lines = View.Lines(FishPlan.Build(ctx), false)
    -- No line should have kind "step".
    for i = 1, #lines do
        assert(lines[i].kind ~= "step", "line " .. i .. " should not have kind step")
        assert(not lines[i].text:match("^Cooking prep"), "line " .. i .. " should not start with Cooking prep")
    end
    -- The last line should be kind "link".
    assert_eq(lines[#lines].kind, "link", "last line kind is link")
end

function tests.StatusLines(_, assert_eq)
    local _, View = loadView()
    local lines1 = View.Lines({ status = "no-character" }, false)
    assert_eq(#lines1, 1, "no-character has one line")
    assert_eq(lines1[1].text, "Pick a character at the left to see a fish plan.", "no-character line text")

    local lines2 = View.Lines({ status = "not-horde", name = "Oa" }, false)
    assert_eq(#lines2, 1, "not-horde has one line")
    assert_eq(lines2[1].text, "The fish plan covers Horde characters only. Oa is not Horde.", "not-horde line text")

    local lines3 = View.Lines({ status = "no-fishing", name = "Oa" }, false)
    assert_eq(#lines3, 1, "no-fishing has one line")
    assert_eq(lines3[1].text, "Oa has no Fishing recorded. Learn Fishing, log in once, and the plan appears.", "no-fishing line text")
end

function tests.Expanded(_, assert_eq)
    local FishPlan, View = loadView()
    local model = FishPlan.Build(ctxFor(34, 75, 53, 150))
    local lines = View.Lines(model, true)
    local t = texts(lines)
    assert_eq(#lines, 26, "expanded view has 26 lines")
    -- Lines 1 to 12 are the same as collapsed.
    assert_eq(t[1], "Oc, level 20, Thunder Bluff: Fishing 34 of 75, Cooking 53 of 150", "line 1 text")
    assert_eq(lines[1].kind, "head", "line 1 kind")
    assert_eq(t[2], "Fishing stop for Fishing 34: Durotar coast", "line 2 text")
    assert_eq(lines[2].kind, "hero", "line 2 kind")
    assert_eq(t[3], "Stand at: the coast next to Lau'Tiki, south of Sen'jin Village (spot unknown; Forever guide)", "line 3 text")
    assert_eq(t[4], "Done when: Fishing 75 (41 more points, about 40 catches; estimate from guide counts)", "line 4 text")
    assert_eq(t[5], "If a cast is refused (skill too low or no fish): the stop is wrong. Try the next row in More and the catch log will note it.", "line 5 text")
    assert_eq(t[6], "Durotar is level 1-10 (Classic ref); Oc is level 20, outside that range.", "line 6 text")
    assert_eq(t[7], "Cooking points here: Longjaw Mud Snapper (Classic ref share).", "line 7 text")
    assert_eq(t[8], "Not verified by a catch here yet.", "line 8 text")
    assert_eq(t[9], "Cooking prep (uses fish already in the bags; estimates)", "line 9 text")
    assert_eq(lines[9].kind, "head", "line 9 kind")
    assert_eq(t[10], "1. Cook 21 Raw Longjaw Mud Snapper from the bags: about 19 points, Cooking about 72 (estimate, not promised).", "line 10 text")
    assert_eq(lines[10].kind, "step", "line 10 kind")
    assert_eq(t[11], "2. Learn Expert Cooking before Cooking reaches 150 (needs Cooking 125 and the Expert Cookbook).", "line 11 text")
    assert_eq(lines[11].kind, "step", "line 11 kind")
    assert_eq(t[12], "Where Oc cooks (a fire or an inn) is not stated by any source here: unknown", "line 12 text")
    assert_eq(lines[12].kind, "unknown", "line 12 kind")
    assert_eq(t[13], "Hide more", "line 13 text")
    assert_eq(lines[13].kind, "link", "line 13 kind")
    assert_eq(t[14], "Stops", "line 14 text")
    assert_eq(lines[14].kind, "head", "line 14 kind")
    assert_eq(t[15], "Durotar coast: Durotar, level 1-10 (Classic ref); drops Slitherskin Mackerel 59.7%, Brilliant Smallfish 22.2%, Longjaw Mud Snapper 15.5% (Classic share); guide stop.", "line 15 durotar stop")
    assert_eq(t[17], "Sun Rock Retreat pond: Stonetalon Mountains, level 15-25 (Classic ref); drops unknown (unknown); guide stop; bring 7 Nightcrawlers from Kulwia (2 are needed until Fishing 150).", "line 17 stonetalon stop")
    assert_eq(t[19], "Dustwallow Marsh swamp: Dustwallow Marsh, level unknown; drops unknown (unknown); guide stop.", "line 19 dustwallow stop")
    assert_eq(t[20], "The Barrens: The Barrens, level 10-33 (Classic ref); drops Longjaw Mud Snapper 17.9%, Bristle Whisker Catfish 6.4%, Slitherskin Mackerel 5.5%, Rainbow Fin Albacore 8.0% (Classic share); candidate, not verified; skill to fish unknown; Albacore drop in Forever unknown.", "line 20 barrens stop")
    assert_eq(t[21], "Once the catch log holds 30 catches in a zone, your own share replaces the Classic one (tagged your data). The log keys by zone only.", "line 21 note")
    assert_eq(lines[21].kind, "note", "line 21 kind")
    assert_eq(t[22], "After Fishing 75: learn Journeyman Fishing (needs Fishing 50 and character level 10).", "line 22 after rank")
    assert_eq(t[25], "Cooking 53 to 100 is about 52 Raw Longjaw Mud Snapper at 10c = 5s 20c (estimate at 1.1 crafts per point). Fishing is for Fishing skill; Cooking rides along.", "line 25 cost")
    assert_eq(t[26], "Other cooks are not planned in this version.", "line 26 other cooks")
end

function tests.OwnShareLine(_, assert_eq)
    local FishPlan, View = loadView()
    local ctx = ctxFor(34, 75, 53, 150, {
        catches = { Durotar = { [6303] = { count = 45 }, [6289] = { count = 15 } } },
    })
    local lines = View.Lines(FishPlan.Build(ctx), true)
    assert_eq(lines[15].text, "Durotar coast: Durotar, level 1-10 (Classic ref); drops Slitherskin Mackerel 75.0%, Longjaw Mud Snapper 25.0% (your data); verified by your catches.", "line 15 own share")
end

function tests.NoPrice(_, assert_eq)
    local FishPlan, View = loadView()
    local ctx = ctxFor(34, 75, 53, 150)
    ctx.price = function() return nil end
    local lines = View.Lines(FishPlan.Build(ctx), true)
    assert_eq(lines[25].text, "Cooking 53 to 100 is about 52 Raw Longjaw Mud Snapper, no price known (estimate at 1.1 crafts per point). Fishing is for Fishing skill; Cooking rides along.", "line 25 no price")
end

function tests.MoneyText(_, assert_eq)
    local _, View = loadView()
    assert_eq(View.MoneyText(10), "10c", "MoneyText(10)")
    assert_eq(View.MoneyText(520), "5s 20c", "MoneyText(520)")
    assert_eq(View.MoneyText(12345), "1g 23s 45c", "MoneyText(12345)")
    assert_eq(View.MoneyText(10000), "1g", "MoneyText(10000)")
    assert_eq(View.MoneyText(nil), nil, "MoneyText(nil)")
end

return tests