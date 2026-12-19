local ns = ...

local fixture = loadfile("tests/mehloskills_plan_fixture.lua")
assert(fixture, "cannot load plan fixture")
local F = fixture()

_ = ns

local STEP_SMELT = F.step("Mining", "Smelt Bronze", 2841, 10, 20, { { id = 2840, n = 1 } })

local function pick(guid, prof, levels)
    return { guid = guid, profession = prof, levels = levels }
end

local tests = {}

-- The step yield is a fact about the recipe, so every character's saved
-- copy of the same recipe id feeds one pool and the step uses the largest
-- count seen, even when the crafting character itself saved less or nothing.
tests.maker_output_counts_pool_across_characters = function(_, assert_eq)
    -- Pooled 3 beats the crafter's own 2, and fills in for a crafter
    -- whose own copy carries no count at all.
    local db = {}
    F.char(db, "G1", "Mehl", "Oc")
    F.prof(db, "G1", "Mining", 10, 75, {
        F.recipe(2670, "Smelt Bronze", true, 2841, { { id = 2840, n = 1 } }, { makes = 2 }),
    })
    F.char(db, "G2", "Mehl", "Oa")
    F.prof(db, "G2", "Mining", 10, 75, {
        F.recipe(2670, "Smelt Bronze", true, 2841, { { id = 2840, n = 1 } }, { makes = 3 }),
    })
    F.char(db, "G3", "Mehl", "Ot")
    F.prof(db, "G3", "Mining", 10, 75, {
        F.recipe(2670, "Smelt Bronze", true, 2841, { { id = 2840, n = 1 } }, nil),
    })
    local picks = { pick("G1", "Mining", 10), pick("G3", "Mining", 10) }
    local res = F.build(db, nil, { STEP_SMELT }, nil, picks)

    assert_eq(res.picks[1].steps[1].makes, 3, "own 2 loses to pooled 3")
    assert_eq(res.picks[2].steps[1].makes, 3, "no own count takes pooled 3")

    -- A second character alone can supply the pool for everyone else.
    local db2 = {}
    F.char(db2, "G1", "Mehl", "Oc")
    F.prof(db2, "G1", "Mining", 10, 75, {
        F.recipe(2670, "Smelt Bronze", true, 2841, { { id = 2840, n = 1 } }, nil),
    })
    F.char(db2, "G2", "Mehl", "Oa")
    F.prof(db2, "G2", "Mining", 10, 75, {
        F.recipe(2670, "Smelt Bronze", true, 2841, { { id = 2840, n = 1 } }, { makes = 3 }),
    })
    F.char(db2, "G3", "Mehl", "Ot")
    F.prof(db2, "G3", "Mining", 10, 75, {
        F.recipe(2670, "Smelt Bronze", true, 2841, { { id = 2840, n = 1 } }, nil),
    })
    local res2 = F.build(db2, nil, { STEP_SMELT }, nil, { pick("G3", "Mining", 10) })
    assert_eq(res2.picks[1].steps[1].makes, 3, "only counted character feeds the pool")

    -- The crafter's own larger count is never lowered by the pool.
    local db3 = {}
    F.char(db3, "G1", "Mehl", "Oc")
    F.prof(db3, "G1", "Mining", 10, 75, {
        F.recipe(2670, "Smelt Bronze", true, 2841, { { id = 2840, n = 1 } }, { makes = 5 }),
    })
    F.char(db3, "G2", "Mehl", "Oa")
    F.prof(db3, "G2", "Mining", 10, 75, {
        F.recipe(2670, "Smelt Bronze", true, 2841, { { id = 2840, n = 1 } }, { makes = 3 }),
    })
    local res3 = F.build(db3, nil, { STEP_SMELT }, nil, { pick("G1", "Mining", 10) })
    assert_eq(res3.picks[1].steps[1].makes, 5, "own 5 beats pooled 3")
end

-- A deterministic fuzz: every iteration builds a valid planner input from
-- scratch, damages one to four random parts of it with random junk, and
-- Build must survive it all with a usable result. Only math.random drives
-- every choice so a failing seed can be replayed.
tests.build_never_throws_on_damaged_input_with_a_fixed_seed = function(_, assert_eq)
    math.randomseed(20261219)

    local Plan = F.plan()

    -- Fresh junk every call; the self referencing table especially cannot
    -- be shared across iterations.
    local junkMakers = {}
    junkMakers[#junkMakers + 1] = function() return nil end
    junkMakers[#junkMakers + 1] = function() return true end
    junkMakers[#junkMakers + 1] = function() return false end
    junkMakers[#junkMakers + 1] = function() return 0 end
    junkMakers[#junkMakers + 1] = function() return -1 end
    junkMakers[#junkMakers + 1] = function() return 1.5 end
    junkMakers[#junkMakers + 1] = function() return 1e308 end
    junkMakers[#junkMakers + 1] = function() return -1e308 end
    junkMakers[#junkMakers + 1] = function() return 0 / 0 end
    junkMakers[#junkMakers + 1] = function() return math.huge end
    junkMakers[#junkMakers + 1] = function() return "text" end
    junkMakers[#junkMakers + 1] = function() return "" end
    junkMakers[#junkMakers + 1] = function() return {} end
    junkMakers[#junkMakers + 1] = function() return { 1, 2, 3 } end
    junkMakers[#junkMakers + 1] = function() return { guid = 5 } end
    junkMakers[#junkMakers + 1] = function() return function() end end
    junkMakers[#junkMakers + 1] = function() return function() error("boom") end end
    junkMakers[#junkMakers + 1] = function()
        local loop = {}
        loop.self = loop
        return loop
    end

    local function junk()
        return junkMakers[math.random(#junkMakers)]()
    end

    -- Replace one field at most three table levels down, or the whole
    -- value when there is nothing to walk into.
    local function damageNested(value)
        local current = value
        for _ = 1, 3 do
            if type(current) ~= "table" then
                return junk()
            end
            local keys = {}
            for key in pairs(current) do
                keys[#keys + 1] = key
            end
            if #keys == 0 then
                return junk()
            end
            local key = keys[math.random(#keys)]
            local child = current[key]
            if type(child) ~= "table" or math.random(2) == 1 then
                current[key] = junk()
                return value
            end
            current = child
        end
        if type(current) ~= "table" then
            return junk()
        end
        local keys = {}
        for key in pairs(current) do
            keys[#keys + 1] = key
        end
        if #keys == 0 then
            return junk()
        end
        current[keys[math.random(#keys)]] = junk()
        return value
    end

    -- Load the real Stock module into its own namespace so the stock index
    -- can be rebuilt from the (possibly damaged) saved bags db each
    -- iteration, exactly the way production builds it.
    local stockChunk = loadfile("MehloSkills/Stock.lua")
    assert(stockChunk, "cannot load MehloSkills/Stock.lua")
    local stockNs = {}
    stockChunk("MehloSkills", stockNs)

    local function baseInput()
        local recipes = {
            Mining = {
                F.recipe(2670, "Smelt Bronze", true, 2841, { { id = 2840, n = 1 } }, { makes = 2 }),
            },
            Smithing = {
                F.recipe(3400, "Bracers", true, 2868, { { id = 2841, n = 3 } }, { makes = 1 }),
            },
        }
        local skills = { characters = {} }
        for _, guid in ipairs({ "G1", "G2" }) do
            local profs = {}
            for profName, list in pairs(recipes) do
                profs[profName] = { skill = 10, max = 75, skillAtScan = 10, recipes = F.copy(list) }
            end
            skills.characters[guid] = { name = "Mehl", professions = profs }
        end
        local bags = F.bagsDB()
        F.hold(bags, "G1", "bags", 2840, 20)
        F.hold(bags, "G2", "bags", 2841, 20)
        local steps = {
            F.step("Mining", "Smelt Bronze", 2841, 10, 20, { { id = 2840, n = 1 } }),
            F.step("Smithing", "Bracers", 2868, 10, 20, { { id = 2841, n = 3 } }),
        }
        local input = {
            skills = skills,
            stock = nil,
            steps = F.stepsFn(steps),
            price = F.priceFn({ [2840] = { unit = 100, seen = 900 } }),
            banks = { G1 = true },
            picks = {
                { guid = "G1", profession = "Mining", levels = 10 },
                { guid = "G2", profession = "Smithing", levels = 5 },
            },
            now = 1000,
        }
        return input, bags
    end

    -- The stock index is never damaged directly: it is a table Stock.Build
    -- makes itself and is not saved. Damage lands on the saved bags db
    -- instead, and the index is rebuilt from it each iteration.
    local stockBuildThrows = 0
    for i = 1, 400 do
        local input, bags = baseInput()
        local count = math.random(4)
        local names = { "skills", "bags", "steps", "price", "banks", "picks", "now" }
        for _ = 1, count do
            local target = names[math.random(#names)]
            local value = bags
            if target ~= "bags" then
                value = input[target]
            end
            if math.random(2) == 1 then
                value = junk()
            else
                value = damageNested(value)
            end
            if target == "bags" then
                bags = value
            else
                input[target] = value
            end
        end
        local okStock, stock = pcall(stockNs.Stock.Build, bags)
        if okStock then
            input.stock = stock
        else
            stockBuildThrows = stockBuildThrows + 1
            input.stock = nil
        end
        local ok, err = pcall(Plan.Build, input)
        assert_eq(ok, true, "iteration " .. i .. " threw: " .. tostring(err))
        if ok then
            assert_eq(type(err), "table", "iteration " .. i .. " returned a non table result")
            assert_eq(type(err.picks), "table", "iteration " .. i .. " result has no picks table")
            assert_eq(type(err.buyTotal), "number", "iteration " .. i .. " result has no numeric buyTotal")
        end
    end

    assert_eq(stockBuildThrows, 0, "Stock.Build threw on damaged saved data in " .. stockBuildThrows .. " iterations")
end

return tests
