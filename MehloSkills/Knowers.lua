local _, ns = ...

local Knowers = {}
ns.Knowers = Knowers

-- A pure index over the saved professions data: which characters have
-- learned which recipes, keyed both by recipe id and by the item the
-- recipe crafts. The module reads no globals and touches no UI, so
-- tests can load it standalone.

Knowers.builds = 0

-- One recipe id maps to one sorted guid list; appending a guid only
-- when it is not already there keeps duplicates out of the lists.
local function addKnower(index, key, guid)
    local guids = index[key]
    if not guids then
        guids = {}
        index[key] = guids
    end
    -- Membership is a linear scan instead of a side flag table, since
    -- the lists stay short and the flag would cost more bookkeeping.
    for _, existing in ipairs(guids) do
        if existing == guid then
            return
        end
    end
    guids[#guids + 1] = guid
end

-- Build the index from scratch. Anything damaged in the save simply
-- contributes nothing: no errors, no partial entries.
function Knowers.Build(skillsDB)
    Knowers.builds = Knowers.builds + 1
    local index = { byRecipe = {}, byOut = {} }
    if type(skillsDB) ~= "table" or type(skillsDB.characters) ~= "table" then
        return index
    end
    for guid, record in pairs(skillsDB.characters) do
        if type(guid) == "string" and type(record) == "table"
            and type(record.professions) == "table" then
            for _, prof in pairs(record.professions) do
                if type(prof) == "table" and type(prof.recipes) == "table" then
                    for _, entry in ipairs(prof.recipes) do
                        -- Only a well formed learned entry counts; a
                        -- positive number recipe id is the key it is
                        -- filed under.
                        if type(entry) == "table" and entry.learned == true
                            and type(entry.recipeID) == "number" and entry.recipeID > 0 then
                            addKnower(index.byRecipe, entry.recipeID, guid)
                            -- The out index only takes a positive number
                            -- item id; a learned entry without one still
                            -- counts for the recipe alone.
                            if type(entry.out) == "number" and entry.out > 0 then
                                addKnower(index.byOut, entry.out, guid)
                            end
                        end
                    end
                end
            end
        end
    end
    -- Ascending guid order everywhere so output is stable and readable.
    for _, guids in pairs(index.byRecipe) do
        table.sort(guids)
    end
    for _, guids in pairs(index.byOut) do
        table.sort(guids)
    end
    return index
end

-- The cache for Get: a snapshot of the shape of the saved data plus the
-- index built from it. Rebuilding only happens when something changed.
local cache = nil

-- A cheap fingerprint of the data: table references and list lengths
-- only. Recipe entries are never walked here, so calling Get stays far
-- cheaper than building.
local function snapshotOf(skillsDB)
    local chars = skillsDB.characters
    local snap = { db = skillsDB, chars = chars, records = {} }
    for guid, record in pairs(chars) do
        if type(guid) == "string" and type(record) == "table"
            and type(record.professions) == "table" then
            local profs = {}
            for name, prof in pairs(record.professions) do
                -- Only string names with table professions are tracked;
                -- anything else in the save is noise the index ignores.
                if type(name) == "string" and type(prof) == "table" then
                    local recipes = prof.recipes
                    profs[name] = {
                        recipes = type(recipes) == "table" and recipes or nil,
                        count = type(recipes) == "table" and #recipes or 0,
                    }
                end
            end
            snap.records[guid] = { professions = record.professions, profs = profs }
        end
    end
    return snap
end

-- Compare two snapshots: same db and characters tables, and for each
-- string guid the same professions table, the same recipe table
-- references and the same list lengths.
local function sameSnapshot(a, b)
    if a.db ~= b.db or a.chars ~= b.chars then
        return false
    end
    for guid, ra in pairs(a.records) do
        local rb = b.records[guid]
        if not rb or ra.professions ~= rb.professions then
            return false
        end
        for name, pa in pairs(ra.profs) do
            local pb = rb.profs[name]
            if not pb or pa.recipes ~= pb.recipes or pa.count ~= pb.count then
                return false
            end
        end
        -- The profession name set must match too, not just the shared
        -- names, or a removed profession would go unnoticed.
        for name in pairs(rb.profs) do
            if not ra.profs[name] then
                return false
            end
        end
    end
    -- Also catch records that disappeared from the save entirely.
    for guid in pairs(b.records) do
        if not a.records[guid] then
            return false
        end
    end
    return true
end

-- Return the cached index while the data looks unchanged, otherwise
-- rebuild once and remember the new shape. The snapshot is taken once
-- per call either way.
function Knowers.Get(skillsDB)
    if type(skillsDB) ~= "table" or type(skillsDB.characters) ~= "table" then
        return nil
    end
    local snap = snapshotOf(skillsDB)
    if cache and sameSnapshot(cache.snapshot, snap) then
        return cache.index
    end
    local index = Knowers.Build(skillsDB)
    cache = { snapshot = snap, index = index }
    return index
end

-- The guid list for one recipe id, or an empty list when the index is
-- damaged or the recipe is unknown, so callers can ipairs the result.
function Knowers.Of(index, recipeID)
    if type(index) ~= "table" or type(index.byRecipe) ~= "table" then
        return {}
    end
    return index.byRecipe[recipeID] or {}
end

-- The guid list for one crafted item, with the same empty list rule.
function Knowers.Making(index, itemID)
    if type(index) ~= "table" or type(index.byOut) ~= "table" then
        return {}
    end
    return index.byOut[itemID] or {}
end

return Knowers
