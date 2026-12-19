local _, ns = ...
local Plan = {}
ns.Plan = Plan

-- Pure planner over saved skills data, a stock index, a route steps
-- function and a price function. It reads no frames and no globals,
-- everything it needs is passed in.

local function isNum(v)
    return type(v) == "number" and v == v and v > -math.huge and v < math.huge
end

local function isInt(v)
    return isNum(v) and v == math.floor(v)
end

local function displayName(record, guid)
    local first = type(record) == "table" and record.name or nil
    if type(first) ~= "string" or first == "" then
        return tostring(guid)
    end
    local surname = record.surname
    if type(surname) == "string" and surname ~= "" then
        return first .. " " .. surname
    end
    return first
end

local function cleanReagents(list, qtyKey)
    local out = {}
    if type(list) ~= "table" then
        return out
    end
    for _, e in ipairs(list) do
        if type(e) == "table" and isNum(e.id) and e.id > 0 and isNum(e[qtyKey]) and e[qtyKey] > 0 then
            out[#out + 1] = { id = e.id, n = e[qtyKey] }
        end
    end
    return out
end

local function cleanEntries(list)
    local entries = {}
    if type(list) ~= "table" then
        return entries
    end
    for _, e in ipairs(list) do
        if type(e) == "table" and isNum(e.from) and isNum(e.to) and math.floor(e.to) > math.floor(e.from) then
            local out = nil
            if isNum(e.out) and e.out > 0 then
                out = e.out
            end
            entries[#entries + 1] = {
                recipe = (type(e.recipe) == "string") and e.recipe or "",
                out = out,
                from = math.floor(e.from),
                to = math.floor(e.to),
                r = cleanReagents(e.r, "n"),
            }
        end
    end
    for i = 1, #entries do
        entries[i].index = i
    end
    return entries
end

local function entriesFor(stepsFn, profName)
    if type(stepsFn) ~= "function" then
        return {}
    end
    local ok, list = pcall(stepsFn, profName)
    if not ok then
        return {}
    end
    return cleanEntries(list)
end

local function checkPick(skills, pick)
    if type(pick) ~= "table" or type(pick.guid) ~= "string" or type(pick.profession) ~= "string" then
        return nil, "bad-pick"
    end
    local chars = type(skills) == "table" and skills.characters or nil
    local record = type(chars) == "table" and chars[pick.guid] or nil
    if type(record) ~= "table" then
        return nil, "unknown-character"
    end
    local profs = record.professions
    local prof = type(profs) == "table" and profs[pick.profession] or nil
    if type(prof) ~= "table" or not isNum(prof.skill) or not isNum(prof.max) or prof.skill < 0 then
        return { record = record }, "no-profession"
    end
    if not isInt(pick.levels) or pick.levels < 1 then
        return { record = record, prof = prof }, "bad-levels"
    end
    return { record = record, prof = prof }, nil
end

local function badPick(pick, info, reason)
    local entry = { ok = false, reason = reason, steps = {}, gaps = {} }
    if type(pick) == "table" then
        if type(pick.guid) == "string" then
            entry.guid = pick.guid
        end
        if type(pick.profession) == "string" then
            entry.profession = pick.profession
        end
    end
    if info and info.record then
        entry.name = displayName(info.record, pick.guid)
    end
    return entry
end

local function newPick(pick, info)
    local skill = math.floor(info.prof.skill)
    local max = math.max(skill, math.floor(info.prof.max))
    local requested = skill + pick.levels
    local target = math.min(requested, max)
    return {
        guid = pick.guid,
        name = displayName(info.record, pick.guid),
        profession = pick.profession,
        ok = true,
        from = skill,
        requested = requested,
        target = target,
        capped = requested > max,
        max = max,
        noSteps = false,
        steps = {},
        gaps = {},
    }
end

-- Find the saved recipe record for a route entry. Prefer a learned match
-- over an unlearned one so a real known recipe wins over a mere sighting.
local function savedRecipeFor(prof, entry)
    local list = prof.recipes
    if type(list) ~= "table" then
        return nil
    end
    local kept = nil
    for _, rec in ipairs(list) do
        if type(rec) == "table" then
            local match = false
            if entry.out ~= nil then
                match = rec.out == entry.out
            else
                match = rec.name == entry.recipe and entry.recipe ~= ""
            end
            if match then
                if kept == nil then
                    kept = rec
                elseif rec.learned == true and kept.learned ~= true then
                    kept = rec
                end
                if kept.learned == true then
                    return kept
                end
            end
        end
    end
    return kept
end

local function knownState(prof, saved)
    if type(saved) == "table" then
        if saved.learned == true then
            return "yes"
        end
        return "no"
    end
    if type(prof.recipesSeen) == "number" and prof.recipesSeen > 0 then
        return "no"
    end
    return "unknown"
end

local function yieldFor(saved, from)
    if type(saved) ~= "table" or saved.learned ~= true then
        return nil
    end
    if isNum(saved.trivial) and from >= saved.trivial then
        return "grey"
    end
    local d = saved.diff
    if d == 1 then
        return "yellow"
    elseif d == 2 then
        return "green"
    elseif d == 3 then
        return "grey"
    end
    return nil
end

local function betterEntry(a, b, infoOf)
    local ia = infoOf[a.index]
    local ib = infoOf[b.index]
    if ia.rank ~= ib.rank then
        return ia.rank < ib.rank
    end
    if ia.crafts ~= ib.crafts then
        return ia.crafts > ib.crafts
    end
    return a.index < b.index
end

-- Collect the skill points where coverage can change. Only entry bounds
-- and the range ends matter, so this stays fast even for huge ranges.
local function cutPoints(entries, from, target)
    local set = {}
    local function add(v)
        set[v] = true
    end
    add(from)
    add(target)
    for _, e in ipairs(entries) do
        if e.from > from and e.from < target then
            add(e.from)
        end
        if e.to > from and e.to < target then
            add(e.to)
        end
    end
    local cuts = {}
    for v in pairs(set) do
        cuts[#cuts + 1] = v
    end
    table.sort(cuts)
    return cuts
end

local function chooseSteps(entries, prof, from, target, onHand)
    local steps = {}
    local gaps = {}
    local chosen = {}
    local infoOf = {}
    for _, entry in ipairs(entries) do
        local saved = savedRecipeFor(prof, entry)
        local state = knownState(prof, saved)
        local rank = 1
        if state == "yes" then
            rank = 0
        end
        infoOf[entry.index] = { saved = saved, state = state, rank = rank, crafts = onHand(entry) }
    end
    local cuts = cutPoints(entries, from, target)
    for i = 1, #cuts - 1 do
        local a = cuts[i]
        local b = cuts[i + 1]
        local best = nil
        for _, entry in ipairs(entries) do
            if entry.from <= a and entry.to >= b then
                if best == nil or betterEntry(entry, best, infoOf) then
                    best = entry
                end
            end
        end
        if best == nil then
            local last = gaps[#gaps]
            if last ~= nil and last.to == a then
                last.to = b
            else
                gaps[#gaps + 1] = { from = a, to = b, reason = "no-step" }
            end
        else
            local info = infoOf[best.index]
            local lastStep = steps[#steps]
            if lastStep ~= nil and chosen[#chosen] == best and lastStep.to == a then
                lastStep.to = b
                lastStep.minCrafts = b - lastStep.from
            else
                local recipeID = nil
                if type(info.saved) == "table" and isNum(info.saved.recipeID) then
                    recipeID = info.saved.recipeID
                end
                local makes = 1
                if type(info.saved) == "table" and isNum(info.saved.makes) and info.saved.makes >= 1 then
                    makes = math.floor(info.saved.makes)
                end
                steps[#steps + 1] = {
                    from = a,
                    to = b,
                    recipe = best.recipe,
                    out = best.out,
                    recipeID = recipeID,
                    startsAt = best.from,
                    minCrafts = b - a,
                    makes = makes,
                    known = info.state,
                    yield = yieldFor(info.saved, a),
                    needs = {},
                }
                chosen[#chosen + 1] = best
            end
        end
    end
    return steps, gaps, chosen
end

local function usableStock(input)
    return type(ns.Stock) == "table" and type(input.stock) == "table"
end

local function newResult(input)
    return {
        picks = {},
        sendNow = {},
        sendAfter = {},
        craft = {},
        buy = {},
        unpriced = {},
        buyTotal = 0,
        leftOut = 0,
        learn = {},
        contested = {},
        oldest = nil,
        undated = {},
        banksUnrecorded = {},
        banksKnown = type(input.banks) == "table",
        oldestPrice = nil,
        loops = {},
        stockMissing = not usableStock(input),
        priceMissing = type(input.price) ~= "function",
    }
end

function Plan.Build(input)
    if type(input) ~= "table" then
        input = {}
    end
    local result = newResult(input)
    local picks = type(input.picks) == "table" and input.picks or {}
    for i, pick in ipairs(picks) do
        local info, reason = checkPick(input.skills, pick)
        if reason then
            result.picks[i] = badPick(pick, info, reason)
        else
            local good = newPick(pick, info)
            local entries = entriesFor(input.steps, pick.profession)
            if #entries == 0 then
                good.noSteps = true
                if good.target > good.from then
                    good.gaps = { { from = good.from, to = good.target, reason = "no-step" } }
                end
            else
                local steps, gaps = chooseSteps(entries, info.prof, good.from, good.target, function()
                    return 0
                end)
                good.steps = steps
                good.gaps = gaps
            end
            result.picks[i] = good
        end
    end
    return result
end

return Plan
