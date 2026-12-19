-- Fixture helpers for planner tests. Kept out of *_test.lua so the runner
-- never executes this file on its own; later test files require it for setup.

local F = {}

-- Create or fetch a character record so professions have a place to land.
function F.char(db, guid, name, surname)
    db.characters = db.characters or {}
    local record = { name = name, surname = surname, professions = {} }
    db.characters[guid] = record
    return record
end

-- Fill in one profession on an existing character record.
function F.prof(db, guid, profName, skill, max, recipes)
    local prof = { skill = skill, max = max, skillAtScan = skill, recipes = recipes or {} }
    db.characters[guid].professions[profName] = prof
    return prof
end

-- extra is copied last so it can override the base fields and carry
-- optional keys like diff, makes and trivial.
function F.recipe(recipeID, name, learned, out, r, extra)
    local recipe = { recipeID = recipeID, name = name, learned = learned, out = out, r = r }
    if type(extra) == "table" then
        for key, value in pairs(extra) do
            recipe[key] = value
        end
    end
    return recipe
end

function F.bagsDB()
    return { characters = {} }
end

-- A record always gets bagItems so the character counts as known even
-- when only bank or mail holdings are faked.
-- isBound is built from an explicit comparison so false stays false
-- instead of falling through an "and/or" idiom to nil.
function F.hold(bagsDB, guid, place, itemID, count, opts)
    local record = bagsDB.characters[guid]
    if not record then
        record = { bagItems = {}, lastSeen = 1000 }
        bagsDB.characters[guid] = record
    end
    local listName
    if place == "bags" then
        listName = "bagItems"
    elseif place == "bank" then
        listName = "bankItems"
    else
        listName = "mailItems"
    end
    local list = record[listName]
    if not list then
        list = {}
        record[listName] = list
    end
    local isBound = false
    if type(opts) == "table" and opts.bound == true then
        isBound = true
    end
    local seen = 1000
    if type(opts) == "table" and type(opts.seen) == "number" then
        seen = opts.seen
    end
    list[#list + 1] = { itemID = itemID, count = count, isBound = isBound }
    if place == "bank" then
        record.bankScannedAt = seen
    else
        record.lastSeen = seen
    end
end

-- Load the real Stock module against a fresh namespace so the snapshot
-- builder under test is the same code production runs.
function F.stock(bagsDB)
    local chunk = loadfile("MehloSkills/Stock.lua")
    assert(chunk, "cannot load MehloSkills/Stock.lua")
    local nsTable = {}
    chunk("MehloSkills", nsTable)
    return nsTable.Stock.Build(bagsDB)
end

function F.step(prof, recipe, out, from, to, r)
    return { prof = prof, recipe = recipe, out = out, from = from, to = to, r = r, src = "WH" }
end

-- Each call gets its own copy so a test mutating a returned step cannot
-- leak into the shared list or into results handed to other calls.
function F.stepsFn(list)
    return function(profName)
        local matched = {}
        for _, entry in ipairs(list) do
            if entry.prof == profName then
                matched[#matched + 1] = F.copy(entry)
            end
        end
        if #matched == 0 then
            return nil
        end
        return matched
    end
end

-- A fresh table per call so the planner cannot hold onto or mutate the
-- price map's inner tables across lookups.
function F.priceFn(map)
    return function(itemID)
        local entry = map[itemID]
        if type(entry) == "table" then
            return { unit = entry.unit, seen = entry.seen }
        end
        return nil
    end
end

-- Load Stock first because the planner reads nsTable.Stock when Plan.lua
-- initialises.
function F.plan()
    local nsTable = {}
    local stockChunk = loadfile("MehloSkills/Stock.lua")
    assert(stockChunk, "cannot load MehloSkills/Stock.lua")
    stockChunk("MehloSkills", nsTable)
    local chunk = loadfile("MehloSkills/Plan.lua")
    assert(chunk, "cannot load MehloSkills/Plan.lua")
    chunk("MehloSkills", nsTable)
    assert(type(nsTable.Plan) == "table", "Plan.lua did not define ns.Plan")
    return nsTable.Plan
end

function F.build(skills, bagsDB, stepList, prices, picks, extra)
    local Plan = F.plan()
    local stock = nil
    if type(bagsDB) == "table" then
        stock = F.stock(bagsDB)
    end
    local input = {
        skills = skills,
        stock = stock,
        steps = F.stepsFn(stepList or {}),
        price = F.priceFn(prices or {}),
        picks = picks,
    }
    if type(extra) == "table" then
        for key, value in pairs(extra) do
            input[key] = value
        end
    end
    return Plan.Build(input)
end

-- Deep copy restricted to plain tables; every other value is immutable
-- for test purposes and can be shared as is.
function F.copy(value)
    if type(value) ~= "table" then
        return value
    end
    local result = {}
    for key, item in pairs(value) do
        result[key] = F.copy(item)
    end
    return result
end

-- Hand written deep equality: comparing in both directions catches keys
-- present on only one side, which == on table identities would miss.
function F.same(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then
        return a == b
    end
    for key, value in pairs(a) do
        if not F.same(value, b[key]) then
            return false
        end
    end
    for key in pairs(b) do
        if a[key] == nil then
            return false
        end
    end
    return true
end

return F
