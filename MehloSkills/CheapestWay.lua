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
    if not (savePct >= 0.10) or not (save >= 100) or not (save + backLoss >= 0) then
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
