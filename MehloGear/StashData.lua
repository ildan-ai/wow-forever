local _, ns = ...

local StashData = {}
ns.StashData = StashData

-- Read-only views over the saved shapes of the bag addon (characters with
-- bag/bank items) and the skills addon (characters with professions). The
-- saved files can be damaged or partially written, so every field is
-- checked before use and junk collapses to nothing instead of erroring.

-- Keys of a table sorted ascending, so output order is stable no matter
-- how pairs walks the hash. Only keys of the wanted type are kept, since
-- a plain `<` cannot compare across types.
local function sortedKeys(t, wantType)
    local keys = {}
    for k in pairs(t) do
        if type(k) == wantType then
            keys[#keys + 1] = k
        end
    end
    table.sort(keys, function(a, b)
        return a < b
    end)
    return keys
end

-- Bank items: the flat list wins when it holds anything, otherwise the
-- tabs contribute in ascending bagID order (skipping junk keys and tabs).
local function bankSource(record)
    local flat = record.bankItems
    if type(flat) == "table" and next(flat) ~= nil then
        return flat
    end
    local tabs = record.bankTabs
    if type(tabs) ~= "table" then
        return nil
    end
    local ids = {}
    for id in pairs(tabs) do
        if type(id) == "number" then
            ids[#ids + 1] = id
        end
    end
    table.sort(ids, function(a, b)
        return a < b
    end)
    local merged = {}
    for _, id in ipairs(ids) do
        local tab = tabs[id]
        if type(tab) == "table" and type(tab.items) == "table" then
            for _, entry in ipairs(tab.items) do
                merged[#merged + 1] = entry
            end
        end
    end
    return merged
end

-- A saved item becomes a holding entry only when it identifies a real
-- item with a positive stack; link and the bind flag fall back to nil.
local function holdingFrom(entry, place)
    if type(entry) ~= "table" then
        return nil
    end
    local itemID = entry.itemID
    local count = entry.count
    if type(itemID) ~= "number" or itemID <= 0
        or type(count) ~= "number" or count < 1 then
        return nil
    end
    local isBound
    if type(entry.isBound) == "boolean" then
        isBound = entry.isBound
    end
    return {
        itemID = itemID,
        link = type(entry.link) == "string" and entry.link or nil,
        count = count,
        isBound = isBound,
        place = place,
    }
end

-- Every character in the bag addon's save, keyed by guid, as a flat item
-- list tagged with where each item sits.
function StashData.Holdings(bagsDB)
    local out = {}
    if type(bagsDB) ~= "table" or type(bagsDB.characters) ~= "table" then
        return out
    end
    for guid, record in pairs(bagsDB.characters) do
        if type(guid) == "string" and type(record) == "table" then
            local char = {
                lastSeen = type(record.lastSeen) == "number" and record.lastSeen > 0 and record.lastSeen or nil,
                bankScannedAt = type(record.bankScannedAt) == "number" and record.bankScannedAt > 0 and record.bankScannedAt or nil,
                items = {},
            }
            if type(record.bagItems) == "table" then
                for _, entry in ipairs(record.bagItems) do
                    local holding = holdingFrom(entry, "bags")
                    if holding then
                        char.items[#char.items + 1] = holding
                    end
                end
            end
            local bankItems = bankSource(record)
            if bankItems then
                for _, entry in ipairs(bankItems) do
                    local holding = holdingFrom(entry, "bank")
                    if holding then
                        char.items[#char.items + 1] = holding
                    end
                end
            end
            out[guid] = char
        end
    end
    return out
end

-- A reagent list is copied only when every entry is a well formed id/qty
-- pair; one bad entry anywhere and the list stays nil.
local function reagentsFrom(raw)
    if type(raw) ~= "table" or next(raw) == nil then
        return nil
    end
    local reagents = {}
    for _, entry in ipairs(raw) do
        if type(entry) ~= "table"
            or type(entry.id) ~= "number" or entry.id <= 0
            or type(entry.qty) ~= "number" or entry.qty <= 0
            or entry.qty ~= math.floor(entry.qty) then
            return nil
        end
        reagents[#reagents + 1] = { id = entry.id, qty = entry.qty }
    end
    return reagents
end

-- Learnable outputs per character: learned recipes with a positive out,
-- deduplicated by out with the first sighting winning.
function StashData.Recipes(skillsDB)
    local out = {}
    if type(skillsDB) ~= "table" or type(skillsDB.characters) ~= "table" then
        return out
    end
    for guid, record in pairs(skillsDB.characters) do
        if type(guid) == "string" and type(record) == "table"
            and type(record.professions) == "table" then
            local seen = {}
            local list = {}
            for _, name in ipairs(sortedKeys(record.professions, "string")) do
                local prof = record.professions[name]
                if type(prof) == "table" and type(prof.recipes) == "table" then
                    for _, recipe in ipairs(prof.recipes) do
                        if type(recipe) == "table" and recipe.learned == true
                            and type(recipe.out) == "number" and recipe.out > 0
                            and not seen[recipe.out] then
                            seen[recipe.out] = true
                            list[#list + 1] = {
                                out = recipe.out,
                                reagents = reagentsFrom(recipe.r),
                            }
                        end
                    end
                end
            end
            if #list > 0 then
                out[guid] = list
            end
        end
    end
    return out
end

-- A cheap change marker over both saves: counts only, no item walking, so
-- comparing two markers detects any added item, recipe or timestamp.
function StashData.Marker(bagsDB, skillsDB)
    local bagPart = {}
    if type(bagsDB) == "table" and type(bagsDB.characters) == "table" then
        for _, guid in ipairs(sortedKeys(bagsDB.characters, "string")) do
            local record = bagsDB.characters[guid]
            if type(record) == "table" then
                local lastSeen = 0
                if type(record.lastSeen) == "number" then
                    lastSeen = record.lastSeen
                end
                local bagItems = 0
                if type(record.bagItems) == "table" then
                    bagItems = #record.bagItems
                end
                local source = bankSource(record)
                local bankItems = 0
                if type(source) == "table" then
                    bankItems = #source
                end
                bagPart[#bagPart + 1] = guid .. "=" .. lastSeen .. "/" .. bagItems .. "/" .. bankItems
            end
        end
    end
    local skillPart = {}
    if type(skillsDB) == "table" and type(skillsDB.characters) == "table" then
        for _, guid in ipairs(sortedKeys(skillsDB.characters, "string")) do
            local record = skillsDB.characters[guid]
            if type(record) == "table" and type(record.professions) == "table" then
                local parts = {}
                for _, name in ipairs(sortedKeys(record.professions, "string")) do
                    local prof = record.professions[name]
                    if type(prof) == "table" then
                        local recipesSeen = 0
                        if type(prof.recipesSeen) == "number" then
                            recipesSeen = prof.recipesSeen
                        end
                        local count = 0
                        if type(prof.recipes) == "table" then
                            count = #prof.recipes
                        end
                        parts[#parts + 1] = name .. ":" .. recipesSeen .. ":" .. count
                    end
                end
                skillPart[#skillPart + 1] = guid .. "=" .. table.concat(parts, ",")
            end
        end
    end
    return "b:" .. table.concat(bagPart, ";") .. "|s:" .. table.concat(skillPart, ";")
end

return StashData
