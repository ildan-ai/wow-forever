local _, ns = ...

local Fish = {}
ns.Fish = Fish

Fish.CRAFTS_PER_POINT = 1.1

-- Return true when v is a finite (non-NaN, non-infinite) number.
local function finite(v)
    return type(v) == "number" and v == v and v > -math.huge and v < math.huge
end

-- Format an age in seconds into a human string: "today" for < 86400, else Nd ago.
-- Returns nil when now or t is not a finite number.
local function ageText(now, t)
    if not finite(now) or not finite(t) or t <= 0 then
        return nil
    end
    local age = now - t
    if age < 0 then age = 0 end
    if age < 86400 then
        return "today"
    else
        return math.floor(age / 86400) .. "d ago"
    end
end

-- Build a display name from name and optional surname.
local function displayName(name, surname)
    if type(name) ~= "string" then
        return nil
    end
    if type(surname) == "string" and surname ~= "" then
        return name .. " " .. surname
    end
    return name
end

-- Check whether a character's profession recipes table includes the given output with learned=true.
local function recipeKnown(recipes, out)
    if type(recipes) ~= "table" or next(recipes) == nil then
        return false
    end
    for _, recipe in ipairs(recipes) do
        if type(recipe) == "table" and recipe.out == out and recipe.learned == true then
            return true
        end
    end
    return false
end

-- Aggregate catch counts across zones for one item; returns total, best zone name, and last timestamp.
local function aggregateCatches(catchData, itemID, now)
    if type(catchData) ~= "table" then
        return nil
    end
    local total = 0
    local bestZone = nil
    local bestCount = -1
    local bestLast = -math.huge
    
    for zoneName, zoneMap in pairs(catchData) do
        if type(zoneName) == "string" and type(zoneMap) == "table" then
            local data = zoneMap[itemID]
            if type(data) == "table" and finite(data.count) and data.count > 0 then
                local count = data.count
                local last = finite(data.last) and data.last or 0
                
                total = total + count
                
                -- Determine new best: higher count, then later last, then lexicographically smaller zone name
                if count > bestCount
                    or (count == bestCount and last > bestLast)
                    or (count == bestCount and last == bestLast and zoneName < bestZone) then
                    bestCount = count
                    bestLast = last
                    bestZone = zoneName
                end
            end
        end
    end
    
    if total < 1 then
        return nil
    end
    
    return total, bestZone, bestLast
end

-- Find the first Cooking recipe entry whose reagent list contains itemID.
-- Entry must have valid string recipe and finite from/to/out fields.
local function findCookingEntry(itemID)
    local paths = ns.Paths
    if type(paths) ~= "table" then
        return nil
    end
    local entries = paths.entries
    if type(entries) ~= "table" then
        return nil
    end
    for _, entry in ipairs(entries) do
        if type(entry) == "table"
            and entry.prof == "Cooking"
            and type(entry.r) == "table"
            and type(entry.recipe) == "string"
            and finite(entry.from)
            and finite(entry.to)
            and finite(entry.out) then
            for _, reagent in ipairs(entry.r) do
                if type(reagent) == "table" and reagent.id == itemID then
                    return entry
                end
            end
        end
    end
    return nil
end

-- Append cook line when row is valid.
local function addCookLine(lines, ctx, itemID, row)
    if not row then return end
    lines[#lines + 1] = {
        text = "Cooks into " .. row.recipe .. ", Cooking " .. row.from .. " to " .. row.to,
        r = 1, g = 1, b = 1, wrap = true
    }
end

-- Append character skill lines when row exists and data is valid.
local function addCharacterLines(lines, ctx, itemID, row)
    if not row then return end
    
    if type(ctx.skillsDB) == "table"
        and ctx.skillsDB.version == 1
        and type(ctx.skillsDB.characters) == "table" then
        
        local chars = {}
        for guid, charEntry in pairs(ctx.skillsDB.characters) do
            if type(charEntry) == "table" then
                local professions = charEntry.professions
                if type(professions) == "table" then
                    local cooking = professions.Cooking
                    if type(cooking) == "table" and finite(cooking.skill) then
                        local dispName = displayName(charEntry.name, charEntry.surname)
                        if dispName then
                            chars[#chars + 1] = {
                                guid = guid,
                                name = dispName,
                                entry = charEntry,
                                cooking = cooking
                            }
                        end
                    end
                end
            end
        end
        
        -- Sort by display name, then GUID
        table.sort(chars, function(a, b)
            if a.name ~= b.name then
                return a.name < b.name
            end
            return a.guid < b.guid
        end)
        
        local now = ctx.now
        
        for _, c in ipairs(chars) do
            local text = c.name .. ": Cooking " .. c.cooking.skill
            
            local savedAge = ageText(now, c.entry.lastSeen)
            if savedAge then
                text = text .. " (saved " .. savedAge .. ")"
            end
            
            if recipeKnown(c.cooking.recipes, row.out) then
                text = text .. ", recipe known"
            elseif type(c.cooking.recipes) == "table" and next(c.cooking.recipes) ~= nil then
                text = text .. ", recipe not learned"
            end
            
            lines[#lines + 1] = {
                text = text,
                r = 1, g = 1, b = 1, wrap = true
            }
        end
    end
end

-- Append bags line when row exists and data is valid.
local function addBagsLine(lines, ctx, itemID, row)
    if not row then return end
    
    if type(ctx.bagsDB) == "table"
        and type(ctx.bagsDB.characters) == "table" then
        local playerGUID = ctx.playerGUID
        local charData = ctx.bagsDB.characters[playerGUID]
        if type(charData) == "table" and type(charData.bags) == "table" then
            local n = charData.bags[itemID]
            if finite(n) and n >= 1 then
                local nInt = math.floor(n)
                
                -- Rank is player's Cooking skill if available
                local rank = nil
                if type(ctx.skillsDB) == "table"
                    and type(ctx.skillsDB.characters) == "table" then
                    local pc = ctx.skillsDB.characters[playerGUID]
                    if type(pc) == "table" and type(pc.professions) == "table" then
                        local cp = pc.professions.Cooking
                        if type(cp) == "table" and finite(cp.skill) then
                            rank = cp.skill
                        end
                    end
                end
                
                local text = "In your bags: " .. nInt
                if type(row.r) == "table" and #row.r == 1 and finite(rank) then
                    local reagent = row.r[1]
                    if type(reagent) == "table" and finite(reagent.n) and reagent.n > 0 then
                        local points = math.min(math.floor(nInt / Fish.CRAFTS_PER_POINT / reagent.n), row.to - rank)
                        if points >= 1 then
                            text = text .. ", about " .. points .. " Cooking points (estimate)"
                        end
                    end
                end
                
                lines[#lines + 1] = {
                    text = text,
                    r = 1, g = 1, b = 1, wrap = true
                }
            end
        end
    end
end

-- Append catch line when data is available.
local function addCatchLine(lines, ctx, itemID, row)
    if type(ctx.getCatches) == "function" then
        local okCatch, catches = pcall(ctx.getCatches, ctx.playerGUID)
        if okCatch and type(catches) == "table" then
            local total, zoneName, lastTime = aggregateCatches(catches, itemID, ctx.now)
            if total and zoneName then
                local text = "Caught by you: " .. total .. ", " .. zoneName
                local age = ageText(ctx.now, lastTime)
                if age then
                    text = text .. ", " .. age
                end
                lines[#lines + 1] = {
                    text = text,
                    r = 1, g = 1, b = 1, wrap = true
                }
            end
        end
    end
end

-- Return table of text lines for the tooltip for itemID in context ctx.
-- Guards against invalid ctx and isolates failures so one bad section doesn't prevent others.
function Fish.Lines(itemID, ctx)
    if type(ctx) ~= "table" then
        return {}
    end
    
    local lines = {}
    local ok, row = pcall(findCookingEntry, itemID)
    if not ok then
        row = nil
    end
    
    pcall(addCookLine, lines, ctx, itemID, row)
    pcall(addCharacterLines, lines, ctx, itemID, row)
    pcall(addBagsLine, lines, ctx, itemID, row)
    pcall(addCatchLine, lines, ctx, itemID, row)
    
    return lines
end