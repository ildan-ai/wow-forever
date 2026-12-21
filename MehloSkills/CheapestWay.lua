-- Pure decision helpers for the "cheapest way" advice: no game client
-- dependencies, so tests can loadfile this file directly.

local _, ns = ...
local CheapestWay = {}
ns.CheapestWay = CheapestWay

-- Compare the current route against the alternative. Copper amounts in.
-- Returns { show, savePct, saveCopper, net } when the advice is worth
-- drawing, nil when the inputs are unusable. save > 0 means the alternative
-- costs less up front; backLoss counts reagents the current route refunds
-- that the alternative would not, so it eats into the savings. Returns nil
-- when the alternative spend is unknown (never treated as free).
-- net is save minus backLoss.
function CheapestWay.Compare(routeCost, altCost)
    if type(routeCost) ~= "table" or type(altCost) ~= "table" then
        return nil
    end
    local spend = tonumber(routeCost.spend)
    if spend == nil or spend <= 0 then
        return nil
    end
    local altSpend = tonumber(altCost.spend)
    if altSpend == nil then
        return nil
    end
    local save = spend - altSpend
    local backLoss = (tonumber(routeCost.back) or 0) - (tonumber(altCost.back) or 0)
    local savePct = save / spend
    local net = save - backLoss
    if not (savePct >= 0.10) or not (save >= 100) or not (net >= 0) then
        return { show = false, savePct = savePct, saveCopper = save, net = net }
    end
    return { show = true, savePct = savePct, saveCopper = save, net = net }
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

-- What the item sells for, times how many one craft makes. Returns
-- { sale = copper } or nil when the sale value is unknown.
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
    if sale == nil then
        return nil
    end
    return { sale = sale }
end

-- Make-or-buy for one reagent: does a learned recipe craft the item, and
-- does its raw material cost at buy prices beat the market price? recipes
-- is the profession's saved recipe list (prof.recipes). Returns
-- { craftCost, craftName, perUnit, buyCost, makes } or nil when no learned
-- recipe outputs the item or any price is missing. craftCost is the cost
-- of one craft; perUnit divides it by the yield so it compares against
-- the per-unit buyCost. When several learned recipes make the item, the
-- cheapest per unit wins.
function CheapestWay.PartCost(itemId, recipes, priceFn)
    if type(itemId) ~= "number" or type(recipes) ~= "table" or type(priceFn) ~= "function" then
        return nil
    end
    local buy = priceFn(itemId)
    if type(buy) ~= "table" or type(buy.unit) ~= "number" then
        return nil
    end
    local best = nil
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
                local result = {
                    craftCost = craftCost,
                    craftName = type(rec.name) == "string" and rec.name or "",
                    perUnit = craftCost / makes,
                    buyCost = buy.unit,
                    makes = makes,
                }
                -- Keep the lowest perUnit; an earlier recipe wins a tie.
                if best == nil or result.perUnit < best.perUnit then
                    best = result
                end
            end
        end
    end
    return best
end

-- The copper price of having qty of item on hand. Held units are free
-- (they already count against stock), the rest is bought at the market
-- unit price or, when allowMake and a learned recipe outputs the item,
-- crafted from raw materials that are themselves only held or bought
-- (parts of a part are never made). When crafting wins, the chosen
-- craft's stock snapshot replaces `stock` so callers see the raw
-- materials consumed and any leftover units. Returns the copper cost or
-- nil when neither buying nor crafting can be priced.
local function acquire(stock, item, qty, priceFn, recipes, partMode, allowMake)
    -- Spend what is held first; that part is free.
    local use = math.min(qty, stock[item] or 0)
    stock[item] = (stock[item] or 0) - use
    local rem = qty - use
    if rem <= 0 then
        return 0
    end

    -- Buy the remainder at the market price.
    local buy = nil
    local p = priceFn(item)
    if type(p) == "table" and type(p.unit) == "number" then
        buy = p.unit * rem
    end

    -- Craft the remainder with every learned recipe that outputs it.
    local make = nil
    local makeStock = nil
    if allowMake then
        for _, rec in ipairs(recipes) do
            if type(rec) == "table" and rec.learned == true and rec.out == item
                and type(rec.r) == "table" and #rec.r > 0 then
                local makes = (type(rec.makes) == "number" and rec.makes >= 1) and math.floor(rec.makes) or 1
                local crafts = math.ceil(rem / makes)
                local trial = {}
                for k, v in pairs(stock) do
                    trial[k] = v
                end
                local total = 0
                local ok = true
                for _, r in ipairs(rec.r) do
                    if type(r) ~= "table" or type(r.id) ~= "number"
                        or type(r.qty) ~= "number" or r.qty <= 0 then
                        ok = false
                        break
                    end
                    local c = acquire(trial, r.id, r.qty * crafts, priceFn, recipes, partMode, false)
                    if c == nil then
                        ok = false
                        break
                    end
                    total = total + c
                end
                if ok then
                    local leftover = crafts * makes - rem
                    if leftover > 0 then
                        trial[item] = (trial[item] or 0) + leftover
                    end
                    -- Keep the lowest total; an earlier recipe wins a tie.
                    if make == nil or total < make then
                        make = total
                        makeStock = trial
                    end
                end
            end
        end
    end

    -- Choose: prefer-make always crafts when it can; cheapest takes the
    -- lower of make and buy.
    local choice = nil
    local useMake = false
    if partMode == "prefer-make" and make ~= nil then
        choice = make
        useMake = true
    elseif buy ~= nil and make ~= nil then
        if make < buy then
            choice = make
            useMake = true
        else
            choice = buy
        end
    elseif make ~= nil then
        choice = make
        useMake = true
    elseif buy ~= nil then
        choice = buy
    else
        return nil
    end

    -- Carry the winning craft's stock back so the caller's working copy
    -- shows the raw materials consumed and the leftover units.
    if useMake then
        for k in pairs(stock) do
            stock[k] = nil
        end
        for k, v in pairs(makeStock) do
            stock[k] = v
        end
    end
    return choice
end

-- Make-or-buy for one whole craft span: draws down the crafter's held
-- stock first (held units are free), buys the rest at market prices, and
-- crafts missing items in-house when a learned recipe can beat buying
-- them. Carries the remaining stock through the route so later steps
-- price what is still held instead of paying again. Returns
-- { spend = copper, stock = newStockTable } or nil when any reagent
-- cannot be priced.
function CheapestWay.SpendOnStock(stock, reagents, span, priceFn, recipes, partMode)
    if type(priceFn) ~= "function" or type(span) ~= "number" or span < 1 then
        return nil
    end
    if type(reagents) ~= "table" then
        return nil
    end
    if type(stock) ~= "table" then
        stock = {}
    end
    if type(recipes) ~= "table" then
        recipes = {}
    end
    if partMode ~= "prefer-make" then
        partMode = "cheapest"
    end

    -- Work on a copy: the caller's table is never modified.
    local work = {}
    for k, v in pairs(stock) do
        work[k] = v
    end

    local total = 0
    for _, reagent in ipairs(reagents) do
        if type(reagent) ~= "table" or type(reagent.id) ~= "number"
            or type(reagent.n) ~= "number" or reagent.n <= 0 then
            return nil
        end
        local c = acquire(work, reagent.id, reagent.n * span, priceFn, recipes, partMode, true)
        if c == nil then
            return nil
        end
        total = total + c
    end
    return { spend = total, stock = work }
end

-- For each step in a pick, find the best cheaper alternative among the
-- character's learned orange recipes. Held stock counts as free: the crafter's
-- held items are carried through the route steps in order and each candidate
-- is priced on the stock as it stands before that step. held is a table
-- itemID -> count (nil means nothing held). Parts a learned recipe of any of
-- the crafter's professions can make are made or bought, whichever is cheaper
-- per unit for a candidate and always made for the route.
-- Returns table keyed by step.from -> { recipe, spend, back, savePct,
-- saveCopper, show, parts }, or {} when nothing is cheaper. parts lists
-- the alternative recipe's reagents that a learned recipe crafts cheaper
-- per unit than buying: { itemId, name, buyCost, craftCost, makes }. A
-- candidate that shows is preferred over a hidden one; among those the
-- bigger net (save minus lost sell-back) wins.
--
-- pick: the planner's pick table with steps[].needs
-- skills: the skills db (skills.characters[guid].professions[prof].recipes)
-- priceFn: function(itemID) -> { unit = number } or nil  (MehloMarket_BuyPriceFor)
-- saleFn: function(itemID) -> number or nil  (MehloMarket_SaleValueFor for a single unit after cut)
-- held: table itemID -> count the crafter holds, or nil
function CheapestWay.Alternatives(pick, skills, priceFn, saleFn, held)
    -- Skip steps that are already alternatives (yield is a color hint)
    local steps = type(pick) == "table" and type(pick.steps) == "table" and pick.steps or {}
    if #steps == 0 or type(skills) ~= "table" or type(priceFn) ~= "function" then
        return {}
    end

    -- Find the saved profession to read orange recipes
    local prof = nil
    local record = nil
    if type(skills.characters) == "table" then
        record = skills.characters[pick.guid]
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

    -- Every learned recipe the crafter knows, any profession, in a stable
    -- order: parts are made from these.
    local allRecipes = {}
    local profNames = {}
    for name in pairs(record.professions) do
        profNames[#profNames + 1] = tostring(name)
    end
    table.sort(profNames)
    for _, name in ipairs(profNames) do
        local p = record.professions[name]
        if type(p) == "table" and type(p.recipes) == "table" then
            for _, rec in ipairs(p.recipes) do
                allRecipes[#allRecipes + 1] = rec
            end
        end
    end
    -- The carried stock: a copy, so the caller's table is never changed.
    local stock = {}
    if type(held) == "table" then
        for id, n in pairs(held) do
            stock[id] = n
        end
    end

    local result = {}
    for _, step in ipairs(steps) do
        local from = type(step.from) == "number" and step.from or nil
        local to = type(step.to) == "number" and step.to or nil
        if from ~= nil and to ~= nil and to > from then
            local span = to - from
            local stepName = type(step.recipe) == "string" and step.recipe or ""
            local stepMakes = type(step.makes) == "number" and step.makes or 1

            -- Route per-step cost: what the step's needs cost on the stock as it
            -- stands, making parts the crafter can make.
            local routeReagents = {}
            if type(step.needs) == "table" then
                for _, need in ipairs(step.needs) do
                    if type(need) == "table" and type(need.item) == "number" and type(need.need) == "number"
                        and need.need > 0 then
                        routeReagents[#routeReagents + 1] = { id = need.item, n = need.need }
                    end
                end
            end
            local routeRes = CheapestWay.SpendOnStock(stock, routeReagents, 1, priceFn, allRecipes, "prefer-make")
            local routePriced = routeRes ~= nil
            local routeSpend = routePriced and routeRes.spend or 0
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
                        local altRes = CheapestWay.SpendOnStock(stock, cand.r, span, priceFn, allRecipes, "cheapest")
                        local altPriced = altRes ~= nil
                        local altSpend = altPriced and altRes.spend or 0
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
                                or (cmp.show == bestAlt.show and cmp.net > bestAlt.net)) then
                                bestAlt = {
                                    recipe = cand.name,
                                    spend = altSpend,
                                    back = altBack,
                                    savePct = cmp.savePct,
                                    saveCopper = cmp.saveCopper,
                                    net = cmp.net,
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
                        local part = CheapestWay.PartCost(r.id, allRecipes, priceFn)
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
            -- Carry the stock forward: an unpriced route step leaves it as it was.
            if routePriced then
                stock = routeRes.stock
            end
        end
    end

    return result
end

return CheapestWay
