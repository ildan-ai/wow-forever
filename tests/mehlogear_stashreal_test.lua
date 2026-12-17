local _ = ...

-- End-to-end stash tests: instead of stubbing the verdicts, the real
-- Gear.Judge runs through Tooltip.JudgeAtOrAhead under the stash
-- scheduler, so link texts, binding rules, crafting and the slice budget
-- are checked through the whole pipeline the shipped addon uses.

local F = loadfile("tests/mehlogear_fixture.lua")()

-- The chest stat triples used across the tests.
local function chestStats(agility, stamina, armor)
    return {
        ITEM_MOD_AGILITY_SHORT = agility,
        ITEM_MOD_STAMINA_SHORT = stamina,
        RESISTANCE0_NAME = armor,
    }
end

local CAND_STATS = chestStats(50, 20, 300)

-- Registers one item in both the judge's api items (by link) and the
-- env's item facts (by id); factOverrides tweaks the default facts.
local function newItem(items, facts, id, link, stats, factOverrides)
    items[link] = { stats = stats }
    local fact = {
        link = link,
        equipLoc = "INVTYPE_CHEST",
        minLevel = 10,
        classID = 4,
        subclassID = 3,
        bindType = 2,
    }
    if factOverrides then
        for key, value in pairs(factOverrides) do
            fact[key] = value
        end
    end
    facts[id] = fact
end

-- Guids on server 100, the counter rendered as eight hex digits.
local function guid(n)
    return "Player-100-" .. string.format("%08x", n)
end

-- A HUNTER level 40 record on server 100, Horde.
local function hunterRecord(n, name, surname, slots)
    local extra = { guid = guid(n), name = name, faction = "Horde" }
    if surname then
        extra.surname = surname
    end
    return F.record("HUNTER", 40, slots, extra)
end

-- One saved bags entry in the shape the bag addon writes.
local function bagItem(id, link, isBound, count)
    return { itemID = id, count = count or 1, link = link, isBound = isBound }
end

-- Loads Data, Weights and Judge through the fixture, then the stash
-- files into the same namespace, with CreateFrame hidden so Stash.lua
-- makes no frame.
local function freshNs()
    local ns = F.load()
    local savedFrame = _G.CreateFrame
    _G.CreateFrame = nil
    for _, file in ipairs({ "Tooltip.lua", "StashData.lua", "StashIndex.lua", "StashText.lua", "Stash.lua" }) do
        local chunk = loadfile("MehloGear/" .. file)
        assert(chunk, "cannot load MehloGear/" .. file)
        chunk("MehloGear", ns)
    end
    _G.CreateFrame = savedFrame
    return ns
end

-- One stub environment over the given world tables; the judge is the
-- real one, reading the api built from the test's items.
local function makeEnv(ns, items, facts, gear, bags, skills)
    local env = {}
    env.gearDB = { characters = gear }
    env.bagsDB = { characters = bags }
    env.skillsDB = { characters = skills or {} }
    env.inCombat = function() return false end
    env.queue = {}
    env.after = function(delay, fn)
        env.queue[#env.queue + 1] = { delay = delay, fn = fn }
    end
    env.flush = function()
        while #env.queue > 0 do
            local entry = table.remove(env.queue, 1)
            entry.fn()
        end
    end
    env.clock = function() return os.clock() * 1000 end
    env.now = function() return 1000 end
    local api = F.api(items)
    env.judge = function(record, item)
        return ns.Tooltip.JudgeAtOrAhead(api, record, item)
    end
    env.itemFacts = function(itemID, link)
        return facts[itemID]
    end
    env.itemName = function(id) return "Mat" .. id end
    env.request = function() end
    env.onChange = function() end
    return env
end

-- Wires the env into the fresh namespace and runs fn with HUNTER
-- verified against the fixture weights.
local function runVerified(ns, env, fn)
    ns.Stash.Env = function() return env end
    return F.withVerified(ns.Gear, "HUNTER", fn)
end

local tests = {}

-- 1. The full pipeline: a bound chest stays with its holder, an unbound
-- chest on another character fills an empty slot, and a worn chest that
-- beats both strong chests keeps its wearer upgrade-free.
function tests.EndToEndStash(_, assert_eq)
    local ns = freshNs()
    local items, facts = {}, {}
    newItem(items, facts, 9000, "[WornBetter]", chestStats(500, 100, 900))
    newItem(items, facts, 9001, "[Cand]", CAND_STATS)
    newItem(items, facts, 9002, "[Cand2]", CAND_STATS)
    local mainSlots = {}
    mainSlots[5] = F.slot(9000, "[WornBetter]", "INVTYPE_CHEST")
    local gear = {
        [guid(1)] = hunterRecord(1, "Main", "One", mainSlots),
        [guid(2)] = hunterRecord(2, "Aldo", "Wren", {}),
        [guid(3)] = hunterRecord(3, "Bank", nil, {}),
    }
    local bags = {
        [guid(1)] = { lastSeen = 100, bagItems = { bagItem(9001, "[Cand]", true) }, bankItems = {} },
        [guid(3)] = { lastSeen = 100, bagItems = { bagItem(9002, "[Cand2]", false) }, bankItems = {} },
    }
    local env = makeEnv(ns, items, facts, gear, bags, {})
    runVerified(ns, env, function()
        ns.Stash.Request()
        env.flush()
        local aldo = guid(2)
        assert_eq(ns.Stash.HasUpgrade(aldo, 5), true, "Aldo's empty chest gets an upgrade")
        assert_eq(#ns.Stash.Candidates(aldo, 5), 1, "exactly one candidate for Aldo")
        assert_eq(ns.Stash.Lines(aldo, 5)[1].text,
            "Better in your stash: [Cand2] - Bank's bags, for the empty slot",
            "the bank alt's unbound chest is the one candidate")
        assert_eq(ns.Stash.HasUpgrade(guid(1), 5), false,
            "Main's worn chest beats both strong chests")
    end)
end

-- 2. A bound chest the target carries himself is reported in his own
-- voice, as the one candidate for his empty slot.
function tests.BoundItemOnlyForHolder(_, assert_eq)
    local ns = freshNs()
    local items, facts = {}, {}
    newItem(items, facts, 9000, "[WornBetter]", chestStats(500, 100, 900))
    newItem(items, facts, 9001, "[Cand]", CAND_STATS)
    local mainSlots = {}
    mainSlots[5] = F.slot(9000, "[WornBetter]", "INVTYPE_CHEST")
    local gear = {
        [guid(1)] = hunterRecord(1, "Main", "One", mainSlots),
        [guid(2)] = hunterRecord(2, "Aldo", "Wren", {}),
        [guid(3)] = hunterRecord(3, "Bank", nil, {}),
    }
    local bags = {
        [guid(2)] = { lastSeen = 100, bagItems = { bagItem(9001, "[Cand]", true) }, bankItems = {} },
    }
    local env = makeEnv(ns, items, facts, gear, bags, {})
    runVerified(ns, env, function()
        ns.Stash.Request()
        env.flush()
        local aldo = guid(2)
        assert_eq(#ns.Stash.Candidates(aldo, 5), 1, "exactly one candidate for Aldo")
        assert_eq(ns.Stash.Lines(aldo, 5)[1].text,
            "Better in your stash: [Cand] - already in your bags, for the empty slot",
            "the holder's own bound chest is reported as carried")
    end)
end

-- 3. An unverified class gets no verdicts at all, so its empty slot
-- stays silent even with a partner holding a strong unbound chest.
function tests.SilentStaysSilent(_, assert_eq)
    local ns = freshNs()
    local items, facts = {}, {}
    newItem(items, facts, 9001, "[Cand]", CAND_STATS)
    local gear = {
        [guid(5)] = F.record("DRUID", 40, {}, { guid = guid(5), name = "Dru", faction = "Horde" }),
        [guid(6)] = hunterRecord(6, "Bank", nil, {}),
    }
    local bags = {
        [guid(6)] = { lastSeen = 100, bagItems = { bagItem(9001, "[Cand]", false) }, bankItems = {} },
    }
    local env = makeEnv(ns, items, facts, gear, bags, {})
    runVerified(ns, env, function()
        F.withUnverified(ns.Gear, "DRUID", function()
            ns.Stash.Request()
            env.flush()
            local dru = guid(5)
            assert_eq(ns.Stash.HasUpgrade(dru, 5), false, "no upgrade for the unverified class")
            assert_eq(#ns.Stash.Candidates(dru, 5), 0, "the unverified class keeps no candidates")
        end)
    end)
end

-- 4. The full craft pipeline: a partner's recipe becomes a craft
-- candidate for an empty slot, with the material summary counting what
-- the crafter holds and where the rest sits.
function tests.CraftEndToEnd(_, assert_eq)
    local ns = freshNs()
    local items, facts = {}, {}
    newItem(items, facts, 9100, "[Craft]", CAND_STATS)
    -- The reagent is carried as an item, so it needs facts that say it
    -- is not equippable.
    newItem(items, facts, 7001, "[Mat7001]", CAND_STATS, { equipLoc = "" })
    local gear = {
        [guid(2)] = hunterRecord(2, "Aldo", "Wren", {}),
        [guid(4)] = hunterRecord(4, "Smith", nil, {}),
        [guid(3)] = hunterRecord(3, "Bank", nil, {}),
    }
    local bags = {
        [guid(4)] = { lastSeen = 100, bagItems = { bagItem(7001, nil, true) }, bankItems = {} },
        [guid(3)] = { lastSeen = 100, bagItems = {}, bankItems = { bagItem(7001, nil, false, 3) } },
    }
    local skills = {
        [guid(4)] = {
            professions = {
                Leatherworking = {
                    recipesSeen = 1,
                    recipes = { { learned = true, out = 9100, r = { { id = 7001, qty = 2 } } } },
                },
            },
        },
    }
    local env = makeEnv(ns, items, facts, gear, bags, skills)
    runVerified(ns, env, function()
        ns.Stash.Request()
        env.flush()
        local aldo = guid(2)
        assert_eq(#ns.Stash.Candidates(aldo, 5), 1, "exactly one candidate for Aldo")
        local lines = ns.Stash.Lines(aldo, 5)
        assert_eq(lines[1].text, "Smith can make: [Craft] for the empty slot",
            "the partner's recipe is the craft candidate")
        assert_eq(lines[2].text, "mats: 1/2 Mat7001 (3 in Bank's bank)",
            "the mats line counts the crafter's stock and the bank")
    end)
end

-- Like CraftEndToEnd but with Mehlo Bags not loaded (bagsDB nil):
-- nothing is known about holdings, so the craft still shows with its
-- plain line but no mats line.
function tests.CraftWithoutBags(_, assert_eq)
    local ns = freshNs()
    local items, facts = {}, {}
    newItem(items, facts, 9100, "[Craft]", CAND_STATS)
    newItem(items, facts, 7001, "[Mat7001]", CAND_STATS, { equipLoc = "" })
    local gear = {
        [guid(2)] = hunterRecord(2, "Aldo", "Wren", {}),
        [guid(4)] = hunterRecord(4, "Smith", nil, {}),
    }
    local skills = {
        [guid(4)] = {
            professions = {
                Leatherworking = {
                    recipesSeen = 1,
                    recipes = { { learned = true, out = 9100, r = { { id = 7001, qty = 2 } } } },
                },
            },
        },
    }
    local env = makeEnv(ns, items, facts, gear, nil, skills)
    env.bagsDB = nil
    runVerified(ns, env, function()
        ns.Stash.Request()
        env.flush()
        local aldo = guid(2)
        assert_eq(ns.Stash.HasUpgrade(aldo, 5), true, "the craft still fills the empty slot")
        local lines = ns.Stash.Lines(aldo, 5)
        assert_eq(#lines, 1, "exactly one line for Aldo")
        assert_eq(lines[1].text, "Smith can make: [Craft] for the empty slot",
            "the craft line shows without a mats line")
    end)
end

-- 5. The worst case: ten characters, four hundred unique chests and one
-- hundred and fifty recipes each, all judged by the real judge. The
-- build must be cut into many slices, no slice may run away, and every
-- target keeps the capped three candidates.
function tests.WorstCaseRebuild(_, assert_eq)
    local ns = freshNs()
    local items, facts = {}, {}
    local gear, bags, skills = {}, {}, {}
    local guids = {}
    local nextID = 1001
    for i = 1, 10 do
        local g = guid(9 + i)
        guids[i] = g
        local wornID = 9000 + i
        items["[Worn" .. i .. "]"] = { stats = chestStats(50, 20, 150) }
        local slots = {}
        slots[5] = F.slot(wornID, "[Worn" .. i .. "]", "INVTYPE_CHEST")
        gear[g] = hunterRecord(9 + i, "Char" .. i, nil, slots)
        local bagItems, bankItems = {}, {}
        for _ = 1, 400 do
            local id = nextID
            nextID = nextID + 1
            local link = "[Item" .. id .. "]"
            newItem(items, facts, id, link, chestStats(10 + id % 90, 5 + id % 40, 20 + id % 300))
            local entry = bagItem(id, link, false)
            if id % 2 == 0 then
                bagItems[#bagItems + 1] = entry
            else
                bankItems[#bankItems + 1] = entry
            end
        end
        bags[g] = { lastSeen = 100, bagItems = bagItems, bankItems = bankItems }
        local recipes = {}
        for k = 1, 150 do
            local out = 20000 + (i - 1) * 150 + k
            local link = "[Item" .. out .. "]"
            newItem(items, facts, out, link, chestStats(10 + out % 90, 5 + out % 40, 20 + out % 300))
            recipes[#recipes + 1] = { learned = true, out = out, r = { { id = 7000 + k, qty = 2 } } }
        end
        skills[g] = {
            professions = { Leatherworking = { recipesSeen = 150, recipes = recipes } },
        }
    end
    local env = makeEnv(ns, items, facts, gear, bags, skills)
    runVerified(ns, env, function()
        ns.Stash.Request()
        local slices = 0
        local longest = 0
        while #env.queue > 0 do
            local entry = table.remove(env.queue, 1)
            local t0 = os.clock()
            entry.fn()
            local took = (os.clock() - t0) * 1000
            slices = slices + 1
            if took > longest then
                longest = took
            end
        end
        assert_eq(slices > 20, true, "the build was cut into many slices: " .. slices)
        assert_eq(longest < 60, true, "no slice ran away: " .. longest .. " ms")
        for i = 1, #guids do
            assert_eq(#ns.Stash.Candidates(guids[i], 5), 3,
                "Char" .. i .. " kept the capped three candidates")
        end
    end)
end

return tests
