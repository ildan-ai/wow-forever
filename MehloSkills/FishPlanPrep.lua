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

-- Sum the numeric count of each catch entry in a zone so the player's own
-- total decides whether their data is large enough to replace the guide's.
local function sumCatches(catches, zone)
    if type(catches) ~= "table" or type(catches[zone]) ~= "table" then
        return 0
    end
    local total = 0
    for _, entry in pairs(catches[zone]) do
        if type(entry) == "table" and type(entry.count) == "number" then
            total = total + entry.count
        end
    end
    return total
end

-- Turn a zone's raw catches into share percentages, mapping each item id
-- back to its fish key and skipping ids with no known fish so they stay
-- in the total but add no share row.
local function ownShares(zoneCatches, total)
    local result = {}
    if type(zoneCatches) ~= "table" then
        return result
    end
    local D = ns.FishPlanData
    for itemID, entry in pairs(zoneCatches) do
        if type(entry) == "table" and type(entry.count) == "number" then
            local key = nil
            for k, fish in pairs(D.FISH) do
                if fish.raw == itemID then
                    key = k
                    break
                end
            end
            if key then
                result[#result + 1] = { fish = key, pct = entry.count / total * 100 }
            end
        end
    end
    -- Largest share first; equal shares ordered by fish key so the result
    -- is deterministic.
    table.sort(result, function(a, b)
        if a.pct ~= b.pct then
            return a.pct > b.pct
        end
        return a.fish < b.fish
    end)
    return result
end

-- Build one row per guide stop, labelling each with a verification status
-- and choosing between the player's own shares and the guide's share data.
local function stopRows(ctx)
    local D = ns.FishPlanData
    local rows = {}
    for _, stop in ipairs(D.STOPS) do
        local row = {
            id = stop.id,
            name = stop.name,
            zone = stop.zone,
            zoneLevel = stop.zoneLevel,
            spot = stop.spot,
            needs = stop.needs,
            candidate = stop.candidate,
            alternateOf = stop.alternateOf,
        }
        local total = sumCatches(ctx.catches, stop.zone)
        if total > 0 then
            row.status = "verified by your catches"
        elseif stop.candidate then
            row.status = "candidate, not verified"
        elseif stop.alternateOf then
            row.status = "alternate stop"
        else
            row.status = "guide stop"
        end
        if total >= D.MIN_SAMPLE then
            row.shares = ownShares(ctx.catches[stop.zone], total)
            row.sharesTag = D.TAGS.yours
        elseif stop.shares then
            row.shares = stop.shares
            row.sharesTag = D.TAGS.share
        else
            row.shares = nil
            row.sharesTag = D.TAGS.unknown
        end
        rows[#rows + 1] = row
    end
    return rows
end

-- Build cooking preparation steps and additional model fields.
function FishPlanPrep.Build(ctx, model)
    local D = ns.FishPlanData
    local cooking = model.cooking
    local prep = nil
    local more = { stops = stopRows(ctx), after = {}, afterRich = {} }

    -- Build prep only when cooking data exists.
    if cooking ~= nil then
        prep = {
            steps = {},
            rich = {},
            whereCooks = "Where " .. model.name .. " cooks (a fire or an inn) is not stated by any source here: unknown"
        }

        -- At or above cooking cap: show cap message and stop.
        if cooking.skill >= cooking.max then
            local rank = rankFor(D.COOK_RANKS, cooking.max)
            if rank then
                prep.steps[1] = "Cooking is at its cap of " .. cooking.max .. ": learn " .. rank.learn .. " (needs " .. rank.needs .. ")."
                prep.rich[1] = {
                    text = "Cooking is at its cap of " .. cooking.max .. ": learn " .. rank.learn .. ".",
                    tags = {
                        { text = "cap " .. cooking.max, kind = "yours" },
                        { text = "needs " .. rank.needs, kind = "guide" },
                    }
                }
            else
                prep.steps[1] = "Cooking is at its cap of " .. cooking.max .. ": the next rank is unknown."
                prep.rich[1] = {
                    text = "Cooking is at its cap of " .. cooking.max .. ": the next rank is",
                    tags = {
                        { text = "unknown", kind = "unknown" },
                    }
                }
            end
        else
            -- Find the cooking band for current skill.
            local band = bandFor(cooking.skill)
            if not band then
                prep.steps[1] = "No cooking route in the guide data for Cooking " .. cooking.skill .. ": unknown."
                prep.rich[1] = {
                    text = "No cooking route in the guide data for Cooking " .. cooking.skill .. ":",
                    tags = {
                        { text = "unknown", kind = "unknown" },
                    }
                }
            else
                local fish = D.FISH[band.fish]
                -- Check if recipe needs to be bought.
                local recipe = D.RECIPES[band.fish]
                if recipe and not recipeLearned(ctx, fish) then
                    prep.steps[#prep.steps + 1] = "Buy the " .. plainName(fish) .. " recipe from " .. recipe.sellers .. "."
                    prep.rich[#prep.rich + 1] = {
                        text = "Buy the " .. plainName(fish) .. " recipe from " .. recipe.sellers .. ".",
                        tags = {
                            { text = "recipe not learned", kind = "yours" },
                            { text = "seller", kind = "guide" },
                        }
                    }
                end
                -- Check fish counts in bags.
                if type(ctx.counts) ~= "function" then
                    prep.steps[#prep.steps + 1] = "Bags are not recorded for this character, so the fish on hand are unknown."
                    prep.rich[#prep.rich + 1] = {
                        text = "Bags are not recorded for this character, so the fish on hand are",
                        tags = {
                            { text = "unknown", kind = "unknown" },
                        }
                    }
                else
                    local have = tonumber(ctx.counts(fish.raw)) or 0
                    if have <= 0 then
                        prep.steps[#prep.steps + 1] = "No " .. fish.name .. " in the bags: fish first."
                        prep.rich[#prep.rich + 1] = {
                            text = "No " .. fish.name .. " in the bags: fish first.",
                            tags = {
                                { text = "your data", kind = "yours" },
                            }
                        }
                    else
                        -- Cook only as many fish as the remaining points need.
                        local cap = math.min(band.to, cooking.max) - cooking.skill
                        local need = ceilEps(cap * D.RATE)
                        local cookCount = math.min(have, need)
                        local points = math.min(cap, math.floor(cookCount / D.RATE))
                        prep.steps[#prep.steps + 1] = "Cook " .. cookCount .. " " .. fish.name .. " from the bags: about " .. points .. " points, Cooking about " .. (cooking.skill + points) .. " (estimate, not promised)."
                        prep.rich[#prep.rich + 1] = {
                            text = "Cook " .. cookCount .. " " .. fish.name .. " from the bags: about " .. points .. " points, Cooking about " .. (cooking.skill + points) .. " (estimate, not promised).",
                            tags = {
                                { text = "55 crafts for 50 points", kind = "guide" },
                            }
                        }
                    end
                end
                -- Show next rank to learn before hitting cap.
                local rank = rankFor(D.COOK_RANKS, cooking.max)
                if rank then
                    prep.steps[#prep.steps + 1] = "Learn " .. rank.learn .. " before Cooking reaches " .. cooking.max .. " (needs " .. rank.needs .. ")."
                    prep.rich[#prep.rich + 1] = {
                        text = "Learn " .. rank.learn .. " before Cooking reaches " .. cooking.max .. ".",
                        tags = {
                            { text = "cap " .. cooking.max, kind = "yours" },
                            { text = "needs " .. rank.needs, kind = "guide" },
                        }
                    }
                end
            end
        end
    end

    -- Build after list: fishing ranks above current fishing skill.
    if model.fishing then
        for _, entry in ipairs(D.RANKS) do
            if entry.max >= model.fishing.max then
                more.after[#more.after + 1] = "After Fishing " .. entry.max .. ": learn " .. entry.learn .. " (needs " .. entry.needs .. ")."
                more.afterRich[#more.afterRich + 1] = {
                    text = "After Fishing " .. entry.max .. ": learn " .. entry.learn .. ".",
                    tags = {
                        { text = "needs " .. entry.needs, kind = "guide" },
                    }
                }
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