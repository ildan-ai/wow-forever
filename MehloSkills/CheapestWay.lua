-- Pure decision helpers for the "cheapest way" advice: no game client
-- dependencies, so tests can loadfile this file directly.

local _, ns = ...
local CheapestWay = {}
ns.CheapestWay = CheapestWay

-- Compare the current route against the alternative. Copper amounts in.
-- Returns { show, savePct, saveCopper } when the advice is worth drawing,
-- nil when the inputs are unusable. save > 0 means the alternative costs
-- less up front; backLoss counts reagents the current route refunds that
-- the alternative would not, so it eats into the savings.
function CheapestWay.Compare(routeCost, altCost)
    if type(routeCost) ~= "table" or type(altCost) ~= "table" then
        return nil
    end
    local spend = tonumber(routeCost.spend)
    if spend == nil or spend <= 0 then
        return nil
    end
    local save = spend - (tonumber(altCost.spend) or 0)
    local backLoss = (tonumber(routeCost.back) or 0) - (tonumber(altCost.back) or 0)
    local savePct = save / spend
    if not (savePct >= 0.10) or not (save >= 100) or not (save - backLoss >= 0) then
        return { show = false, savePct = savePct, saveCopper = save }
    end
    return { show = true, savePct = savePct, saveCopper = save }
end

-- Total material cost of one craft: everything in stock is free, the rest
-- is bought at the market unit price. ret/retKnown describe the value of
-- the output when a sale value exists for it. Never throws: any bad input
-- or missing price just collapses the unknown part to nil.
function CheapestWay.CraftCost(ctx, reagents, out, makes)
    local result = { mats = nil, ret = nil, retKnown = false }
    if type(ctx) ~= "table" or type(reagents) ~= "table" then
        return result
    end
    local stock = ctx.stock
    if type(stock) ~= "table" or type(ctx.price) ~= "function" then
        return result
    end
    local total = 0
    for _, reagent in ipairs(reagents) do
        if type(reagent) ~= "table" then
            return result
        end
        local id = reagent.id
        local n = tonumber(reagent.n)
        if id == nil or n == nil then
            return result
        end
        local held = 0
        if not ctx.stockMissing then
            local have = tonumber(stock[id]) or 0
            if have < 0 then
                have = 0
            end
            held = math.min(n, have)
        end
        local rest = n - held
        if rest > 0 then
            local price = ctx.price(id)
            if type(price) ~= "table" or tonumber(price.unit) == nil then
                return result
            end
            total = total + price.unit * rest
        end
    end
    result.mats = total

    if out ~= nil then
        local count = tonumber(makes) or 1
        if type(ctx.saleValue) == "function" then
            local ok, value = pcall(ctx.saleValue, out)
            if ok and type(value) == "number" then
                result.ret = value * count
                result.retKnown = true
            end
        end
    end
    return result
end

-- What the item is worth if you just sell it versus if you disenchant it.
-- The two numbers are independent: either one may be unknown (nil).
function CheapestWay.ReturnValue(ctx, itemID, makes)
    if type(ctx) ~= "table" then
        return nil
    end
    local count = tonumber(makes) or 1
    local sale = nil
    if type(ctx.saleValue) == "function" and itemID ~= nil then
        local ok, value = pcall(ctx.saleValue, itemID)
        if ok and type(value) == "number" then
            sale = value * count
        end
    end
    local disenchant = nil
    if type(MehloSkills_DisenchantValueFor) == "function" then
        local ok, value = pcall(MehloSkills_DisenchantValueFor, itemID)
        if ok then
            disenchant = value
        end
    end
    if sale == nil and disenchant == nil then
        return nil
    end
    return { sale = sale, disenchant = disenchant }
end

-- Make-or-buy for one reagent: does a learned recipe craft the item, and
-- does its raw material cost at buy prices beat the market price? recipes
-- is the profession's saved recipe list (prof.recipes). Returns
-- { craftCost, craftName, perUnit, buyCost, makes } or nil when no learned
-- recipe outputs the item or any price is missing. craftCost is the cost
-- of one craft; perUnit divides it by the yield so it compares against
-- the per-unit buyCost.
function CheapestWay.PartCost(itemId, recipes, priceFn)
    if type(itemId) ~= "number" or type(recipes) ~= "table" or type(priceFn) ~= "function" then
        return nil
    end
    local buy = priceFn(itemId)
    if type(buy) ~= "table" or type(buy.unit) ~= "number" then
        return nil
    end
    for _, rec in ipairs(recipes) do
        if type(rec) == "table" and rec.learned == true and rec.out == itemId
            and type(rec.r) == "table" then
            local craftCost = 0
            local priced = true
            for _, r in ipairs(rec.r) do
                if type(r) ~= "table" or type(r.id) ~= "number" or type(r.qty) ~= "number" then
                    priced = false
                    break
                end
                local p = priceFn(r.id)
                if type(p) ~= "table" or type(p.unit) ~= "number" then
                    priced = false
                    break
                end
                craftCost = craftCost + p.unit * r.qty
            end
            if priced and #rec.r > 0 then
                local makes = (type(rec.makes) == "number" and rec.makes >= 1) and math.floor(rec.makes) or 1
                return {
                    craftCost = craftCost,
                    craftName = type(rec.name) == "string" and rec.name or "",
                    perUnit = craftCost / makes,
                    buyCost = buy.unit,
                    makes = makes,
                }
            end
        end
    end
    return nil
end

-- For each step in a pick, find the best cheaper alternative among the
-- character's learned orange recipes. Buy-all cost (held stock is ignored
-- for the headline -- held-at-sale-value is computed in the hover).
-- Returns table keyed by step.from -> { recipe, spend, back, savePct,
-- saveCopper, show, parts }, or {} when nothing is cheaper. parts lists
-- the alternative recipe's reagents that a learned recipe crafts cheaper
-- per unit than buying: { itemId, name, buyCost, craftCost, makes }. A
-- candidate that shows is preferred over a hidden one with a bigger raw saving.
--
-- pick: the planner's pick table with steps[].needs
-- skills: the skills db (skills.characters[guid].professions[prof].recipes)
-- priceFn: function(itemID) -> { unit = number } or nil  (MehloMarket_BuyPriceFor)
-- saleFn: function(itemID) -> number or nil  (MehloMarket_SaleValueFor for a single unit after cut)
function CheapestWay.Alternatives(pick, skills, priceFn, saleFn)
    -- Skip steps that are already alternatives (yield is a color hint)
    local steps = type(pick) == "table" and type(pick.steps) == "table" and pick.steps or {}
    if #steps == 0 or type(skills) ~= "table" or type(priceFn) ~= "function" then
        return {}
    end

    -- Find the saved profession to read orange recipes
    local prof = nil
    if type(skills.characters) == "table" then
        local record = skills.characters[pick.guid]
        if type(record) == "table" and type(record.professions) == "table" then
            prof = record.professions[pick.profession]
        end
    end
    if type(prof) ~= "table" or type(prof.recipes) ~= "table" then
        return {}
    end

    -- Build list of learned orange (diff == 0) recipes that are NOT the step's own recipe
    local orange = {}
    for _, rec in ipairs(prof.recipes) do
        if type(rec) == "table" and rec.learned == true and rec.diff == 0
            and type(rec.out) == "number" and type(rec.r) == "table" then
            -- Clean reagents (only keep ones with valid id and qty)
            local reagents = {}
            for _, r in ipairs(rec.r) do
                if type(r) == "table" and type(r.id) == "number" and type(r.qty) == "number" and r.qty > 0 then
                    reagents[#reagents + 1] = { id = r.id, n = r.qty }
                end
            end
            if #reagents > 0 then
                orange[#orange + 1] = {
                    name = type(rec.name) == "string" and rec.name or "",
                    out = rec.out,
                    makes = (type(rec.makes) == "number" and rec.makes >= 1) and math.floor(rec.makes) or 1,
                    r = reagents,
                }
            end
        end
    end
    if #orange == 0 then
        return {}
    end

    local result = {}
    for _, step in ipairs(steps) do
        local from = type(step.from) == "number" and step.from or nil
        local to = type(step.to) == "number" and step.to or nil
        if from == nil or to == nil or to <= from then
            break
        end
        local span = to - from
        local stepName = type(step.recipe) == "string" and step.recipe or ""
        local stepMakes = type(step.makes) == "number" and step.makes or 1

        -- Route per-step cost: sum of all needs * unit price
        local routeSpend = 0
        local routePriced = true
        if type(step.needs) == "table" then
            for _, need in ipairs(step.needs) do
                if type(need) == "table" and type(need.item) == "number" and type(need.need) == "number" then
                    local p = priceFn(need.item)
                    if type(p) == "table" and type(p.unit) == "number" then
                        routeSpend = routeSpend + p.unit * need.need
                    else
                        routePriced = false
                    end
                end
            end
        end
        if routePriced then
            -- Route return: sale value of total output
            local routeBack = nil
            if type(step.out) == "number" then
                local sv = saleFn(step.out)
                if type(sv) == "number" then
                    routeBack = sv * span * stepMakes
                end
            end

            local bestAlt = nil
            local bestCand = nil
            for _, cand in ipairs(orange) do
                if cand.name ~= stepName then
                    -- Candidate cost: each reagent * span crafts
                    local altSpend = 0
                    local altPriced = true
                    for _, r in ipairs(cand.r) do
                        local p = priceFn(r.id)
                        if type(p) == "table" and type(p.unit) == "number" then
                            altSpend = altSpend + p.unit * r.n * span
                        else
                            altPriced = false
                            break
                        end
                    end
                    if altPriced then
                        -- Candidate return
                        local altBack = nil
                        local sv = saleFn(cand.out)
                        if type(sv) == "number" then
                            altBack = sv * span * cand.makes
                        end

                        -- Compare
                        local cmp = CheapestWay.Compare(
                            { spend = routeSpend, back = routeBack or 0 },
                            { spend = altSpend, back = altBack or 0 }
                        )
                        if cmp and (bestAlt == nil
                            or (cmp.show and not bestAlt.show)
                            or (cmp.show == bestAlt.show and cmp.saveCopper > bestAlt.saveCopper)) then
                            bestAlt = {
                                recipe = cand.name,
                                spend = altSpend,
                                back = altBack,
                                savePct = cmp.savePct,
                                saveCopper = cmp.saveCopper,
                                show = cmp.show,
                            }
                            bestCand = cand
                        end
                    end
                end
            end

            if bestAlt ~= nil then
                -- Make-or-buy: for each reagent of the alternative's own
                -- recipe (never the route step's needs), is there a learned
                -- recipe that crafts it cheaper per unit than buying it?
                local parts = {}
                for _, r in ipairs(bestCand.r) do
                    local part = CheapestWay.PartCost(r.id, prof.recipes, priceFn)
                    if part ~= nil and part.perUnit < part.buyCost then
                        parts[#parts + 1] = {
                            itemId = r.id,
                            name = part.craftName,
                            buyCost = part.buyCost,
                            craftCost = part.perUnit,
                            makes = part.makes,
                        }
                    end
                end
                if #parts > 0 then
                    bestAlt.parts = parts
                end
                result[from] = bestAlt
            end
        end
    end

    return result
end

-- Expected copper value of disenchanting the item, wrapped defensively so
-- a bad row or a missing material price just means "unknown" instead of a
-- UI error. Returns nil whenever the estimate cannot be made.
function MehloSkills_DisenchantValueFor(itemID, itemLevel, quality, isWeapon)
    local ok, outcomes = pcall(function()
        return ns.Disenchant.Outcomes(quality, itemLevel, isWeapon, itemID)
    end)
    if not ok or type(outcomes) ~= "table" or #outcomes == 0 then
        return nil
    end
    local evOk, value = pcall(function()
        return ns.Disenchant.ExpectedValue(outcomes, function(matID)
            return MehloMarket_BuyPriceFor(matID)
        end)
    end)
    if evOk and type(value) == "number" then
        return value
    end
    return nil
end

return CheapestWay
