local _, ns = ...
local FishPlanPrep = {}
ns.FishPlanPrep = FishPlanPrep

-- Strip leading "Raw " from a fish name for display.
local function plainName(fish)
    return (fish.name:gsub("^Raw ", ""))
end

-- Check if the player has learned a recipe for the given fish.
local function recipeLearned(ctx, fish)
    local record = ctx.record
    if type(record) ~= "table" or type(record.professions) ~= "table" then
        return false
    end
    local cooking = record.professions.Cooking
    if type(cooking) ~= "table" or type(cooking.recipes) ~= "table" then
        return false
    end
    for _, entry in ipairs(cooking.recipes) do
        if type(entry) == "table"
            and entry.learned == true
            and entry.out == fish.cooked then
            return true
        end
    end
    return false
end

-- Find the cooking band that covers the given skill level.
local function bandFor(skill)
    local D = ns.FishPlanData
    for _, row in ipairs(D.COOK_BANDS) do
        if row.from <= skill and skill < row.to then
            return row
        end
    end
    return nil
end

-- Find a rank entry by its max skill value.
local function rankFor(list, max)
    for _, entry in ipairs(list) do
        if entry.max == max then
            return entry
        end
    end
    return nil
end

-- Ceiling with epsilon subtraction to absorb float error.
local function ceilEps(x)
    return math.ceil(x - 1e-9)
end

-- Build cooking preparation steps and additional model fields.
function FishPlanPrep.Build(ctx, model)
    local D = ns.FishPlanData
    local cooking = model.cooking
    local prep = nil
    local more = { stops = {}, after = {} }

    -- Build prep only when cooking data exists.
    if cooking ~= nil then
        prep = {
            steps = {},
            whereCooks = "Where " .. model.name .. " cooks (a fire or an inn) is not stated by any source here: unknown"
        }

        -- At or above cooking cap: show cap message and stop.
        if cooking.skill >= cooking.max then
            local rank = rankFor(D.COOK_RANKS, cooking.max)
            if rank then
                prep.steps[1] = "Cooking is at its cap of " .. cooking.max .. ": learn " .. rank.learn .. " (needs " .. rank.needs .. ")."
            else
                prep.steps[1] = "Cooking is at its cap of " .. cooking.max .. ": the next rank is unknown."
            end
        else
            -- Find the cooking band for current skill.
            local band = bandFor(cooking.skill)
            if not band then
                prep.steps[1] = "No cooking route in the guide data for Cooking " .. cooking.skill .. ": unknown."
            else
                local fish = D.FISH[band.fish]
                -- Check if recipe needs to be bought.
                local recipe = D.RECIPES[band.fish]
                if recipe and not recipeLearned(ctx, fish) then
                    prep.steps[#prep.steps + 1] = "Buy the " .. plainName(fish) .. " recipe from " .. recipe.sellers .. "."
                end
                -- Check fish counts in bags.
                if type(ctx.counts) ~= "function" then
                    prep.steps[#prep.steps + 1] = "Bags are not recorded for this character, so the fish on hand are unknown."
                else
                    local have = tonumber(ctx.counts(fish.raw)) or 0
                    if have <= 0 then
                        prep.steps[#prep.steps + 1] = "No " .. fish.name .. " in the bags: fish first."
                    else
                        -- Calculate cooking points from available fish.
                        local cap = math.min(band.to, cooking.max) - cooking.skill
                        local points = math.min(cap, math.floor(have / D.RATE))
                        prep.steps[#prep.steps + 1] = "Cook " .. have .. " " .. fish.name .. " from the bags: about " .. points .. " points, Cooking about " .. (cooking.skill + points) .. " (estimate, not promised)."
                    end
                end
                -- Show next rank to learn before hitting cap.
                local rank = rankFor(D.COOK_RANKS, cooking.max)
                if rank then
                    prep.steps[#prep.steps + 1] = "Learn " .. rank.learn .. " before Cooking reaches " .. cooking.max .. " (needs " .. rank.needs .. ")."
                end
            end
        end
    end

    -- Build after list: fishing ranks above current fishing skill.
    if model.fishing then
        for _, entry in ipairs(D.RANKS) do
            if entry.max >= model.fishing.max then
                more.after[#more.after + 1] = "After Fishing " .. entry.max .. ": learn " .. entry.learn .. " (needs " .. entry.needs .. ")."
            end
        end
    end

    -- Build cost estimate when cooking data exists and not at cap.
    if cooking and cooking.skill < cooking.max then
        local band = bandFor(cooking.skill)
        if band then
            local points = math.min(band.to, cooking.max) - cooking.skill
            local crafts = ceilEps(points * D.RATE)
            local unit = nil
            if type(ctx.price) == "function" then
                local ok, result = pcall(ctx.price, D.FISH[band.fish].raw)
                if ok and type(result) == "number" then
                    unit = result
                end
            end
            local total = unit and crafts * unit or nil
            more.cost = {
                fish = band.fish,
                from = cooking.skill,
                to = math.min(band.to, cooking.max),
                crafts = crafts,
                unit = unit,
                total = total
            }
        end
    end

    return prep, more
end

return FishPlanPrep