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

local function copyStock(stock)
    local copy = {}
    for k, v in pairs(stock) do
        copy[k] = v
    end
    return copy
end

-- Price the route once, in order. What a step makes is stock for the later
-- steps. `used` is the stock after a step takes its materials, `after` also
-- holds its output.
local function walkRoute(steps, stock, priceFn, recipes)
    local route = {}
    for _, step in ipairs(steps) do
        local from = type(step.from) == "number" and step.from or nil
        local to = type(step.to) == "number" and step.to or nil
        if from ~= nil and to ~= nil and to > from then
            local span = to - from
            local needs = {}
            if type(step.needs) == "table" then
                for _, need in ipairs(step.needs) do
                    if type(need) == "table" and type(need.item) == "number" and type(need.need) == "number"
                        and need.need > 0 then
                        needs[#needs + 1] = { id = need.item, n = need.need }
                    end
                end
            end
            local full = {}
            for _, r in ipairs(needs) do
                full[#full + 1] = { id = r.id, n = r.n }
            end
            local res = CheapestWay.SpendOnStock(stock, needs, 1, priceFn, recipes, "prefer-make")
            local spend = nil
            if res ~= nil then
                spend = res.spend
            else
                -- Unpriced step: it still uses up what is in stock, held or
                -- made. Only that part of its needs is kept.
                local mine = {}
                local left = copyStock(stock)
                for _, r in ipairs(needs) do
                    local n = math.min(r.n, left[r.id] or 0)
                    if n > 0 then
                        left[r.id] = left[r.id] - n
                        mine[#mine + 1] = { id = r.id, n = n }
                    end
                end
                needs = mine
                res = CheapestWay.SpendOnStock(stock, needs, 1, priceFn, recipes, "prefer-make")
            end
            local after = copyStock(res.stock)
            local out = type(step.out) == "number" and step.out or nil
            local count = span * (type(step.makes) == "number" and step.makes or 1)
            if out ~= nil then
                after[out] = (after[out] or 0) + count
            end
            route[#route + 1] = {
                step = step, from = from, span = span, needs = needs, full = full, spend = spend,
                before = stock, used = res.stock, after = after,
                out = out, count = count,
            }
            stock = after
        end
    end
    return route
end

-- Units of a step's output that no later step uses up. Only these can be sold.
-- Held units are taken as used first, and a spare from a later step's own
-- crafting can count here. Both lean toward a higher route return, which can
-- hide a cheaper way but never adds to a saving.
local function unusedOutput(route, i)
    local entry = route[i]
    local left = entry.count
    for k = i + 1, #route do
        left = math.min(left, route[k].used[entry.out] or 0)
    end
    return left
end

-- The items whose stock can change the price of these needs: the needs
-- themselves and the raw materials of any learned recipe that makes one.
local function stockRead(needs, recipes)
    local read = {}
    for _, need in ipairs(needs) do
        read[need.id] = true
        for _, rec in ipairs(recipes) do
            if type(rec) == "table" and rec.learned == true and rec.out == need.id
                and type(rec.r) == "table" then
                for _, r in ipairs(rec.r) do
                    if type(r) == "table" and type(r.id) == "number" then
                        read[r.id] = true
                    end
                end
            end
        end
    end
    return read
end

-- What the later steps cost extra when an alternative at step i leaves less
-- in stock, held or made, than the route does. Leaving more earns no credit.
-- Returns nil when a replacement cannot be priced, because an unknown cost is
-- not free. Only the steps that read a missing item are priced again, so the
-- plan stays quick to build.
local function replaceCost(route, i, altStock, priceFn, recipes)
    local entry = route[i]
    local missing = {}
    for id, n in pairs(entry.after) do
        local gap = n - (altStock[id] or 0)
        if gap > 0 then
            missing[id] = gap
        end
    end
    local extra = 0
    for k = i + 1, #route do
        if next(missing) == nil then
            break
        end
        local later = route[k]
        later.read = later.read or stockRead(later.needs, recipes)
        local touched = false
        for id in pairs(missing) do
            if later.read[id] then
                touched = true
                break
            end
        end
        if touched then
            local stock = {}
            for id in pairs(later.read) do
                stock[id] = (later.before[id] or 0) - (missing[id] or 0)
            end
            local res = CheapestWay.SpendOnStock(stock, later.needs, 1, priceFn, recipes, "prefer-make")
            if res == nil then
                return nil
            end
            extra = extra + res.spend - (later.spend or 0)
            for id in pairs(later.read) do
                local gap = (later.used[id] or 0) - (res.stock[id] or 0)
                -- Negative: making a replacement left a spare unit.
                missing[id] = gap ~= 0 and gap or nil
            end
        end
    end
    return math.max(0, extra)
end

-- Every learned recipe the crafter knows, any profession, in a stable
-- order: parts are made from these.
local function recipesOf(record)
    local allRecipes = {}
    if type(record) ~= "table" or type(record.professions) ~= "table" then
        return allRecipes
    end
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
    return allRecipes
end

-- For each step in a pick, find the best cheaper alternative among the
-- character's learned orange recipes. Held stock counts as free: the crafter's
-- held items are carried through the route steps in order and each candidate
-- is priced on the stock as it stands before that step. held is a table
-- itemID -> count (nil means nothing held). What a route step makes is stock
-- for the later steps and is not counted as sold when they use it. An
-- alternative that leaves a later step short of stock, held or made, is
-- charged for replacing it. Parts a learned recipe of any of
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
-- saleFn: function(itemID) -> number or nil  (the .unit of MehloMarket_SaleValueFor's answer)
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

    local allRecipes = recipesOf(record)
    -- The carried stock: a copy, so the caller's table is never changed.
    local stock = {}
    if type(held) == "table" then
        for id, n in pairs(held) do
            stock[id] = n
        end
    end

    local result = {}
    local route = walkRoute(steps, stock, priceFn, allRecipes)
    for i, entry in ipairs(route) do
        -- An unpriced route step has no alternative.
        if entry.spend ~= nil then
            local stepName = type(entry.step.recipe) == "string" and entry.step.recipe or ""
            local routeSpend = entry.spend
            -- Route return: sale value of the output left over
            local routeBack = nil
            if entry.out ~= nil then
                local sv = saleFn(entry.out)
                if type(sv) == "number" then
                    routeBack = sv * unusedOutput(route, i)
                end
            end

            local bestAlt = nil
            local bestCand = nil
            for _, cand in ipairs(orange) do
                if cand.name ~= stepName then
                    local altRes = CheapestWay.SpendOnStock(entry.before, cand.r, entry.span, priceFn, allRecipes, "cheapest")
                    local extra = nil
                    if altRes ~= nil then
                        extra = replaceCost(route, i, altRes.stock, priceFn, allRecipes)
                    end
                    if extra ~= nil then
                        local altSpend = altRes.spend + extra
                        -- Candidate return
                        local altBack = nil
                        local sv = saleFn(cand.out)
                        if type(sv) == "number" then
                            altBack = sv * entry.span * cand.makes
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
                                r = cand.r,
                                out = cand.out,
                                makes = cand.makes,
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
                result[entry.from] = bestAlt
            end
        end
    end

    return result
end

-- Each alternative in a plan is priced on its own against the route, so two
-- steps that draw on the same held units both count them as free; taking
-- every shown alternative together, the plan's total is priced instead on one
-- stock, walked in step order, and the difference against the unchanged plan
-- is the saving. Returns false when any part cannot be priced.
-- picks: list of { pick = <planner pick with guid and steps>,
-- alts = <the table Alternatives returned for that pick> }, one character,
-- in plan order. held: table itemID -> count, or nil; never modified.
function CheapestWay.TotalSaving(picks, skills, priceFn, held)
    if type(picks) ~= "table" or type(priceFn) ~= "function" then
        return false
    end
    if #picks == 0 then
        return 0
    end
    local record = nil
    if type(skills) == "table" and type(skills.characters) == "table" then
        record = skills.characters[picks[1].pick.guid]
    end
    if type(record) ~= "table" or type(record.professions) ~= "table" then
        return false
    end
    local recipes = recipesOf(record)

    -- All steps of all picks, in order, with their shown alternative.
    local steps = {}
    local altFor = {}
    for _, entry in ipairs(picks) do
        local pick = entry.pick
        local alts = entry.alts
        local pickSteps = type(pick) == "table" and type(pick.steps) == "table" and pick.steps or {}
        for _, step in ipairs(pickSteps) do
            steps[#steps + 1] = step
            if step.from ~= nil
                and type(alts) == "table" and type(alts[step.from]) == "table"
                and alts[step.from].show == true then
                altFor[step] = alts[step.from]
            end
        end
    end

    -- The plan as it stands, on one stock.
    local planStock = {}
    if type(held) == "table" then
        for id, n in pairs(held) do
            planStock[id] = n
        end
    end
    local route = walkRoute(steps, planStock, priceFn, recipes)

    local stock = {}
    if type(held) == "table" then
        for id, n in pairs(held) do
            stock[id] = n
        end
    end
    local saving = 0
    for _, entry in ipairs(route) do
        local alt = altFor[entry.step]
        if alt ~= nil then
            if entry.spend == nil then
                return false
            end
            local res = CheapestWay.SpendOnStock(stock, alt.r, entry.span, priceFn, recipes, "cheapest")
            if res == nil then
                return false
            end
            saving = saving + entry.spend - res.spend
            stock = res.stock
            stock[alt.out] = (stock[alt.out] or 0) + entry.span * alt.makes
        else
            local res = CheapestWay.SpendOnStock(stock, entry.needs, 1, priceFn, recipes, "prefer-make")
            if res == nil then
                return false
            end
            saving = saving + (entry.spend or 0) - res.spend
            stock = res.stock
            if entry.spend == nil then
                -- No price: the step also uses up its other materials that
                -- are now in stock, held or made.
                local totals = {}
                for _, r in ipairs(entry.full) do
                    totals[r.id] = (totals[r.id] or 0) + r.n
                end
                for _, r in ipairs(entry.needs) do
                    totals[r.id] = (totals[r.id] or 0) - r.n
                end
                for id, extra in pairs(totals) do
                    if extra > 0 then
                        stock[id] = (stock[id] or 0) - math.min(extra, stock[id] or 0)
                    end
                end
            end
            if entry.out ~= nil then
                stock[entry.out] = (stock[entry.out] or 0) + entry.count
            end
        end
    end
    return saving
end

return CheapestWay
