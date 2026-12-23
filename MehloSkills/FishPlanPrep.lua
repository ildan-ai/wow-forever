local _, ns = ...
local FishPlanPrep = {}
ns.FishPlanPrep = FishPlanPrep

-- Share list from the player's own zone catches, mapped back to fish keys.
local function ownShares(zoneCatches, total)
    local D = ns.FishPlanData
    local result = {}
    for itemID, entry in pairs(zoneCatches) do
        if type(entry) == "table" and type(entry.count) == "number" then
            for key, fish in pairs(D.FISH) do
                if fish.raw == itemID then
                    result[#result + 1] = { fish = key, pct = entry.count / total * 100 }
                    break
                end
            end
        end
    end
    table.sort(result, function(a, b)
        if a.pct ~= b.pct then
            return a.pct > b.pct
        end
        return a.fish < b.fish
    end)
    return result
end

function FishPlanPrep.Shares(ctx, stop)
    local D = ns.FishPlanData
    local catches = ctx and ctx.catches
    local zone = nil
    if type(catches) == "table" and type(stop) == "table" then
        zone = catches[stop.zone]
    end
    local total = 0
    if type(zone) == "table" then
        for _, entry in pairs(zone) do
            if type(entry) == "table" and type(entry.count) == "number" then
                total = total + entry.count
            end
        end
    end
    local list = nil
    if type(stop) == "table" then
        list = stop.fish
    end
    if total >= D.MIN_SAMPLE then
        local own = ownShares(zone, total)
        if #own > 0 then
            return { list = own, mine = true, chip = "your " .. total .. " catches" }
        end
    elseif total > 0 then
        local parts = {}
        for _, row in ipairs(list or {}) do
            local count = 0
            if type(zone) == "table" and type(row) == "table" then
                local f = D.FISH[row.fish]
                if type(f) == "table" then
                    local e = zone[f.raw]
                    if type(e) == "table" and type(e.count) == "number" then
                        count = e.count
                    end
                end
            end
            parts[#parts + 1] = math.floor(count / total * 100 + 0.5) .. "%"
        end
        local joined = ""
        if #parts == 1 then
            joined = parts[1]
        elseif #parts == 2 then
            joined = parts[1] .. " and " .. parts[2]
        elseif #parts > 2 then
            joined = table.concat(parts, ", ", 1, #parts - 1) .. " and " .. parts[#parts]
        end
        return {
            list = list,
            mine = false,
            chip = "your " .. total .. (total == 1 and " catch: " or " catches: ") .. joined,
        }
    end
    return { list = list, mine = false }
end

local function bandFor(D, x)
    for _, row in ipairs(D.COOK_BANDS) do
        if row.from <= x and x < row.to then
            return row
        end
    end
    return nil
end

local function rankFor(D, cap)
    for _, entry in ipairs(D.COOK_RANKS) do
        if entry.max == cap then
            return entry
        end
    end
    return nil
end

local function learned(ctx, key)
    local D = ns.FishPlanData
    local fish = D.FISH[key]
    if type(fish) ~= "table" then
        return nil
    end
    local record = ctx and ctx.record
    if type(record) ~= "table" or type(record.professions) ~= "table" then
        return nil
    end
    local cooking = record.professions.Cooking
    if type(cooking) ~= "table" then
        return nil
    end
    local recipes = cooking.recipes
    if type(recipes) ~= "table" then
        return nil
    end
    for _, entry in pairs(recipes) do
        if type(entry) == "table" and entry.out == fish.cooked and entry.learned == true then
            return true
        end
    end
    return false
end

function FishPlanPrep.Cooking(ctx, model)
    local D = ns.FishPlanData
    if type(model) ~= "table" then
        return {}
    end
    local cooking = model.cooking
    if type(cooking) ~= "table" or type(cooking.skill) ~= "number"
        or type(cooking.max) ~= "number" or cooking.skill >= 300 then
        return {}
    end
    local s = math.max(cooking.skill, 1)
    local cap = cooking.max
    local b = bandFor(D, s)
    if not b then
        return {}
    end
    local rank = rankFor(D, cap)
    local short = D.FISH[b.fish].short

    local rankText
    if rank then
        local what = rank.act .. (rank.detail or "")
        local lower = what
        if type(what) == "string" and #what > 0 then
            lower = what:sub(1, 1):lower() .. what:sub(2)
        end
        if rank.level and type(model.level) == "number" and model.level < rank.level then
            rankText = "Cooking stops at " .. cap .. " until level " .. rank.level
                .. ". Then " .. lower .. "."
        elseif cooking.skill < rank.skill then
            if rank.detail == "" then
                rankText = what .. " at Cooking " .. rank.skill
                    .. ". Without it Cooking stops at " .. cap .. "."
            else
                rankText = "At Cooking " .. rank.skill .. ", " .. lower
                    .. ". Without it Cooking stops at " .. cap .. "."
            end
        else
            rankText = what .. ". You have the skill for it now. Without it Cooking stops at " .. cap .. "."
        end
    end

    local steps = {}
    local atCap = cooking.skill >= cap
    if atCap and rank == nil then
        return {}
    end
    local target
    if atCap then
        steps[#steps + 1] = rankText
        target = math.min(b.to, cap + 75)
    else
        target = math.min(b.to, cap)
    end
    local have = learned(ctx, b.fish)
    local recipe = D.RECIPES[b.fish]
    if have == false and recipe then
        steps[#steps + 1] = "Buy the " .. short .. " recipe from " .. recipe.sellers .. "."
    end
    local rankFirst = not atCap and rank ~= nil and cooking.skill < rank.skill and rank.skill < target
    if rankFirst then
        steps[#steps + 1] = rankText
    end
    local cook = "Cook " .. short .. " to " .. target .. ". About "
        .. math.ceil((target - s) * D.RATE - 1e-9) .. " fish. Any campfire works."
    if have == false and not recipe then
        cook = cook .. " You do not have that recipe yet."
    end
    steps[#steps + 1] = cook
    if not atCap and rank and not rankFirst then
        steps[#steps + 1] = rankText
    end
    local n = nil
    for _, row in ipairs(D.COOK_BANDS) do
        if row.from == b.to then
            n = row
            break
        end
    end
    local nshort = nil
    if n then
        nshort = D.FISH[n.fish].short
    end
    local text = nil
    if b.to > target then
        if n then
            text = "Keep cooking " .. short .. " to " .. b.to .. ", then " .. nshort .. " to " .. n.to .. "."
        else
            text = "Keep cooking " .. short .. " to " .. b.to .. "."
        end
    elseif n then
        text = "Then " .. nshort .. " to " .. n.to .. "."
    end
    if text and n and learned(ctx, n.fish) == false and D.RECIPES[n.fish] then
        text = text .. " " .. D.RECIPES[n.fish].sellers .. " sells that recipe."
    end
    if text then
        steps[#steps + 1] = text
    end
    return steps
end

return FishPlanPrep
