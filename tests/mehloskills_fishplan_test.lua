local ns = ...

-- FishPlan turns the saved character and the fish guide into one plan
-- model. The module does not exist yet, so every test fails until
-- MehloSkills/FishPlan.lua lands.

-- A fresh module and namespace per test so module state stays clean.
local function loadFishPlan()
    local ns2 = {}
    for _, file in ipairs({ "MehloSkills/FishPlanData.lua", "MehloSkills/FishPlan.lua" }) do
        local chunk = loadfile(file)
        assert(chunk, "cannot load " .. file)
        chunk("MehloSkills", ns2)
    end
    local FishPlan = ns2.FishPlan
    assert(type(FishPlan) == "table", "FishPlan.lua did not define ns.FishPlan")
    return ns2, FishPlan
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

function tests.NoCharacter(_, assert_eq)
    local _, FishPlan = loadFishPlan()
    local model = FishPlan.Build({})
    assert_eq(model.status, "no-character", "an empty ctx has no character")
end

function tests.NotHorde(_, assert_eq)
    local _, FishPlan = loadFishPlan()
    local ctx = ctxFor(34, 75, 53, 75)
    ctx.record.faction = "Alliance"
    local model = FishPlan.Build(ctx)
    assert_eq(model.status, "not-horde", "an Alliance record is not-horde")
end

function tests.FishAtMock(_, assert_eq)
    local _, FishPlan = loadFishPlan()
    local model = FishPlan.Build(ctxFor(34, 75, 53, 75))
    assert_eq(model.status, "ok", "a Horde Orc at 34 fishing is ok")
    assert_eq(model.name, "Oc", "the name is copied from the record")
    assert_eq(model.hero.mode, "fish", "fishing 34 below cap 75 is fish mode")
    assert_eq(model.hero.stop.id, "durotar", "the durotar stop covers skill 34")
    assert_eq(model.hero.doneAt, 75, "doneAt is min(75, 75)")
    assert_eq(model.hero.points, 41, "41 skill points remain at 34")
    assert_eq(model.hero.catches, 40, "ceil(41 * 0.96) is 40 catches")
    assert_eq(model.hero.spot, "the coast next to Lau'Tiki, south of Sen'jin Village",
        "the durotar spot description is carried over")
end

function tests.LearnAtCap(_, assert_eq)
    local _, FishPlan = loadFishPlan()
    local model = FishPlan.Build(ctxFor(75, 75, 53, 75))
    assert_eq(model.hero.mode, "learn", "fishing 75 at cap 75 is learn mode")
    assert_eq(model.hero.rank.learn, "Journeyman Fishing",
        "the RANKS entry with max 75 names Journeyman Fishing")
end

function tests.LiveOverride(_, assert_eq)
    local _, FishPlan = loadFishPlan()
    local ctx = ctxFor(34, 75, 53, 75, {
        live = {
            Fishing = { skill = 135, max = 225 },
            Cooking = { skill = 124, max = 150 },
        },
    })
    local model = FishPlan.Build(ctx)
    assert_eq(model.fishing.skill, 135, "live fishing skill overrides the record")
    assert_eq(model.fishing.max, 225, "live fishing max overrides the record")
    assert_eq(model.cooking.skill, 124, "live cooking skill overrides the record")
    assert_eq(model.hero.stop.id, "stonetalon",
        "the stonetalon stop covers live fishing 135")
    assert_eq(model.hero.doneAt, 205, "doneAt is min(205, 225)")
    assert_eq(model.hero.points, 70, "70 skill points remain at 135")
    assert_eq(model.hero.catches, 224, "ceil(70 * 3.2) is 224 catches")
end

function tests.NoCountPastRows(_, assert_eq)
    local _, FishPlan = loadFishPlan()
    local model = FishPlan.Build(ctxFor(210, 225, 124, 150))
    assert_eq(model.hero.stop.id, "dustwallow",
        "the dustwallow stop covers fishing 210")
    assert_eq(model.hero.catches, nil,
        "CATCHES_PER_POINT has no row for skill 210 so catches is nil")
    assert_eq(model.hero.levelsChar, nil,
        "the dustwallow stop has no zoneLevel so levelsChar is nil")
end

function tests.LevelFit(_, assert_eq)
    local _, FishPlan = loadFishPlan()
    -- Durotar zoneLevel is 1-10; a level 20 Orc is outside that band.
    local low = FishPlan.Build(ctxFor(34, 75, 53, 75))
    assert_eq(low.hero.levelsChar, false,
        "level 20 is outside the durotar 1-10 band")
    -- Orgrimmar zoneLevel is 1-60 (city); the record level is 20,
    -- which is inside that band.
    local high = FishPlan.Build(ctxFor(80, 225, 53, 75))
    assert_eq(high.hero.stop.id, "orgrimmar",
        "the orgrimmar stop covers fishing 80")
    assert_eq(high.hero.levelsChar, true,
        "level 20 is inside the orgrimmar 1-60 (city) band")
end

function tests.CookFish(_, assert_eq)
    local _, FishPlan = loadFishPlan()
    -- Durotar shares: slitherskin, smallfish, longjaw. With cooking 53
    -- the smallfish band 1-50 is done; the learned Longjaw recipe has
    -- trivial 130 so cooking 53 is still under it. Slitherskin has
    -- neither a recipe nor a band, so only longjaw survives.
    local a = FishPlan.Build(ctxFor(34, 75, 53, 75))
    assert_eq(#a.hero.cookFish, 1, "one cookFish entry at cooking 53")
    assert_eq(a.hero.cookFish[1], "longjaw",
        "longjaw is the only still-useful fish at cooking 53")
    -- Same stop, but now cooking is 124 with the same learned recipe
    -- whose trivial is 130, so the recipe branch still counts.
    local b = FishPlan.Build(ctxFor(34, 75, 124, 150))
    assert_eq(#b.hero.cookFish, 1, "one cookFish entry at cooking 124")
    assert_eq(b.hero.cookFish[1], "longjaw",
        "longjaw is the only still-useful fish at cooking 124")
end

function tests.Verified(_, assert_eq)
    local _, FishPlan = loadFishPlan()
    -- Default ctx has no catches, so verified is false.
    local none = FishPlan.Build(ctxFor(34, 75, 53, 75))
    assert_eq(none.hero.verified, false, "no catches data means not verified")
    -- A catches table for the stop's zone with one positive count.
    local yes = FishPlan.Build(ctxFor(34, 75, 53, 75, {
        catches = { Durotar = { [6303] = { count = 40 } } },
    }))
    assert_eq(yes.hero.verified, true,
        "a positive count in the stop zone verifies the plan")
    -- A catches entry with count 0 does not verify.
    local zero = FishPlan.Build(ctxFor(34, 75, 53, 75, {
        catches = { Durotar = { [6303] = { count = 0 } } },
    }))
    assert_eq(zero.hero.verified, false,
        "a zero count in the stop zone does not verify the plan")
    -- Catches under another zone do not verify the durotar stop.
    local other = FishPlan.Build(ctxFor(34, 75, 53, 75, {
        catches = { Barrens = { [6303] = { count = 40 } } },
    }))
    assert_eq(other.hero.verified, false,
        "catches under another zone do not verify durotar")
end

function tests.ReadLiveTable(_, assert_eq)
    local _, FishPlan = loadFishPlan()
    local api = {
        C_SkillInfo = {
            GetNumSkillLines = function() return 3 end,
            GetSkillLineInfo = function(i)
                if i == 1 then return { name = "Professions", isHeader = true } end
                if i == 2 then return { name = "Fishing", rank = 135, maxRank = 225 } end
                if i == 3 then return { name = "Cooking", rank = 124, maxRank = 150 } end
                return nil
            end,
        },
    }
    local live = FishPlan.ReadLive(api)
    assert_eq(live.Fishing.skill, 135, "ReadLive picks the Fishing rank")
    assert_eq(live.Fishing.max, 225, "ReadLive picks the Fishing maxRank")
    assert_eq(live.Cooking.skill, 124, "ReadLive picks the Cooking rank")
    assert_eq(live.Cooking.max, 150, "ReadLive picks the Cooking maxRank")
    assert_eq(FishPlan.ReadLive(nil), nil, "ReadLive(nil) is nil")
    assert_eq(FishPlan.ReadLive({}), nil, "ReadLive of an empty table is nil")
end

return tests