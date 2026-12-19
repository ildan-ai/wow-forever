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
    if type(prof) ~= "table" or not isNum(prof.skill) or not isNum(prof.max) then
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
            result.picks[i] = newPick(pick, info)
        end
    end
    return result
end

return Plan
