local _, ns = ...

-- Pure index math for which of the player's own characters hold or can
-- craft a better item for a target's slot. No client API is called here:
-- everything arrives through a context table so the logic can be tested
-- without a running client.
local StashIndex = {}
ns.StashIndex = StashIndex

-- How many candidates a single slot may carry in the report.
StashIndex.MAX_PER_SLOT = 3
-- How far a craft gain may sit below a stash gain and still compete with it.
StashIndex.CRAFT_CLOSE = 0.10

-- Display name of a character: name, then " surname" when a surname exists.
local function displayName(record)
    if type(record.surname) == "string" and record.surname ~= "" then
        return record.name .. " " .. record.surname
    end
    return record.name
end

-- A faction counts as present only when it holds at least one non-space
-- character, so whitespace-only leftovers from old saves are not partners.
local function hasText(faction)
    for i = 1, #faction do
        local c = faction:sub(i, i)
        if c ~= " " then
            return true
        end
    end
    return false
end

-- The partner set for one target: every target on the same server and
-- faction, the target itself always first, the rest in array order.
local function partners(targets, target)
    local list = { target }
    for _, t in ipairs(targets) do
        if t ~= target and t.server == target.server and t.faction == target.faction then
            list[#list + 1] = t
        end
    end
    return list
end

-- Append one candidate to its slot's list, creating the list on first use.
local function file(result, slot, candidate)
    local list = result[slot]
    if not list then
        list = {}
        result[slot] = list
    end
    list[#list + 1] = candidate
end

-- Total count of one item a character holds, bags and bank alike, bound
-- or not: for mats, everything already with the crafter counts.
local function holderCount(holding, itemID)
    local total = 0
    if holding and type(holding.items) == "table" then
        for _, item in ipairs(holding.items) do
            if item.itemID == itemID then
                total = total + item.count
            end
        end
    end
    return total
end

-- Unbound copies of one item held by the given partners, grouped by
-- holder and place, sorted by holder name then place, so the report is
-- stable no matter what order the holdings were scanned in.
local function elsewhereFor(ctx, others, itemID)
    local groups = {}
    for _, p in ipairs(others) do
        local holding = ctx.holdings[p.guid]
        if holding and type(holding.items) == "table" then
            local sums = {}
            for _, item in ipairs(holding.items) do
                if item.itemID == itemID and item.isBound == false then
                    local place = item.place
                    sums[place] = (sums[place] or 0) + item.count
                end
            end
            for _, place in ipairs({ "bags", "bank" }) do
                local count = sums[place]
                if type(count) == "number" and count > 0 then
                    groups[#groups + 1] = { holderName = p.name, place = place, count = count }
                end
            end
        end
    end
    table.sort(groups, function(a, b)
        if a.holderName ~= b.holderName then
            return a.holderName < b.holderName
        end
        return a.place < b.place
    end)
    return groups
end

-- Material summary for one surviving craft candidate: what the crafter
-- already holds plus where unbound copies sit on the other partners.
local function matsFor(ctx, partnerList, crafterGuid, reagents, requested)
    if reagents == nil then
        return nil
    end
    local others = {}
    for _, p in ipairs(partnerList) do
        if p.guid ~= crafterGuid then
            others[#others + 1] = p
        end
    end
    local mats = {}
    for _, reagent in ipairs(reagents) do
        local name = ctx.itemName(reagent.id)
        if name == nil then
            if not requested[reagent.id] then
                requested[reagent.id] = true
                ctx.request(reagent.id)
            end
            name = "item " .. reagent.id
        end
        mats[#mats + 1] = {
            id = reagent.id,
            name = name,
            need = reagent.qty,
            have = holderCount(ctx.holdings[crafterGuid], reagent.id),
            elsewhere = elsewhereFor(ctx, others, reagent.id),
        }
    end
    return mats
end

-- Sort one slot's candidates by score descending and keep only the best few.
-- Wearable-now candidates rank first so the cap of three cannot drop one in
-- favor of future-level ones.
local function rank(list)
    table.sort(list, function(a, b)
        local nowA = a.atLevel == nil
        local nowB = b.atLevel == nil
        if nowA ~= nowB then
            return nowA
        end
        local sa = a.gain
        if sa == nil then
            sa = math.huge
        end
        if a.kind == "craft" then
            sa = sa - StashIndex.CRAFT_CLOSE
        end
        local sb = b.gain
        if sb == nil then
            sb = math.huge
        end
        if b.kind == "craft" then
            sb = sb - StashIndex.CRAFT_CLOSE
        end
        if sa ~= sb then
            return sa > sb
        end
        -- Stash wins ties over craft, then holder name, then item id.
        local craftA = a.kind == "craft"
        local craftB = b.kind == "craft"
        if craftA ~= craftB then
            return craftB
        end
        local nameA = a.holderName or a.crafterName or ""
        local nameB = b.holderName or b.crafterName or ""
        if nameA ~= nameB then
            return nameA < nameB
        end
        return a.itemID < b.itemID
    end)
    while #list > StashIndex.MAX_PER_SLOT do
        table.remove(list)
    end
end

-- Keep a character only when it can actually receive items: a string key
-- matching its own guid, a server, a usable faction and a display name.
function StashIndex.Targets(characters)
    local list = {}
    if type(characters) ~= "table" then
        return list
    end
    for guid, record in pairs(characters) do
        if type(guid) == "string" and type(record) == "table" and record.guid == guid
            and type(record.name) == "string" and type(record.faction) == "string"
            and hasText(record.faction) and ns.Tooltip.ServerId(record.guid) then
            list[#list + 1] = {
                guid = guid,
                record = record,
                server = ns.Tooltip.ServerId(record.guid),
                faction = record.faction,
                name = displayName(record),
            }
        end
    end
    table.sort(list, function(a, b)
        if a.name ~= b.name then
            return a.name < b.name
        end
        return a.guid < b.guid
    end)
    return list
end

-- Build the per-slot candidate table for one target. Partners are walked in
-- order so the target's own copies and the first partner's copies win.
function StashIndex.ForTarget(ctx, target, targets)
    local result = {}

    local seen = {}
    local craftSeen = {}
    local reagentsOf = {}
    local requested = {}

    local partnerList = partners(targets, target)

    for _, p in ipairs(partnerList) do
        local recipes = ctx.recipes and ctx.recipes[p.guid]
        if type(recipes) == "table" then
            for _, recipe in ipairs(recipes) do
                local out = recipe.out
                if not craftSeen[out] then
                    craftSeen[out] = true
                    local facts = ctx.itemFacts(out, "item:" .. out)
                    if facts == nil then
                        if not requested[out] then
                            requested[out] = true
                            ctx.request(out)
                        end
                    else
                        local slots = nil
                        if type(facts.equipLoc) == "string" then
                            slots = ns.Gear.SlotFor(facts.equipLoc)
                        end
                        -- A partner's output must stay transferable; anything
                        -- that binds to its crafter only counts when the
                        -- target crafts it personally.
                        local craftable = p == target
                        if not craftable and (facts.bindType == 0 or facts.bindType == 2) then
                            craftable = true
                        end
                        if slots and craftable then
                            local verdict, atLevel = ctx.judge(target.record, {
                                itemID = out,
                                link = facts.link,
                                equipLoc = facts.equipLoc,
                                minLevel = facts.minLevel,
                                classID = facts.classID,
                                subclassID = facts.subclassID,
                            })
                            if type(verdict) == "table" and verdict.verdict == "upgrade"
                                and type(verdict.slot) == "number" then
                                local gain = verdict.percent
                                if type(gain) ~= "number" then
                                    gain = nil
                                end
                                local candidate = {
                                    kind = "craft",
                                    itemID = out,
                                    link = facts.link,
                                    gain = gain,
                                    atLevel = atLevel,
                                    crafterGuid = p.guid,
                                    crafterName = p.name,
                                }
                                reagentsOf[candidate] = recipe.reagents
                                file(result, verdict.slot, candidate)
                            end
                        end
                    end
                end
            end
        end
    end

    for _, p in ipairs(partnerList) do
        local holding = ctx.holdings[p.guid]
        if holding and type(holding.items) == "table" then
            local isTarget = p == target
            for _, item in ipairs(holding.items) do
                local movable = isTarget or item.isBound == false
                if movable then
                    local key = item.link
                    if key == nil then
                        key = "item:" .. item.itemID
                    end
                    if not seen[key] then
                        seen[key] = true
                        local facts = ctx.itemFacts(item.itemID, key)
                        if facts == nil then
                            if not requested[item.itemID] then
                                requested[item.itemID] = true
                                ctx.request(item.itemID)
                            end
                        else
                            local slots = nil
                            if type(facts.equipLoc) == "string" then
                                slots = ns.Gear.SlotFor(facts.equipLoc)
                            end
                            if slots then
                                local link = item.link
                                if link == nil then
                                    link = facts.link
                                end
                                local verdict, atLevel = ctx.judge(target.record, {
                                    itemID = item.itemID,
                                    link = link,
                                    equipLoc = facts.equipLoc,
                                    minLevel = facts.minLevel,
                                    classID = facts.classID,
                                    subclassID = facts.subclassID,
                                })
                                if type(verdict) == "table" and verdict.verdict == "upgrade"
                                    and type(verdict.slot) == "number" then
                                    local gain = verdict.percent
                                    if type(gain) ~= "number" then
                                        gain = nil
                                    end
                                    local age = nil
                                    if item.place == "bank" and type(holding.lastSeen) == "number"
                                        and ctx.now >= holding.lastSeen then
                                        age = ctx.now - holding.lastSeen
                                    end
                                    local bankAge = nil
                                    if item.place == "bank" and type(holding.bankScannedAt) == "number"
                                        and ctx.now >= holding.bankScannedAt then
                                        bankAge = ctx.now - holding.bankScannedAt
                                    end
                                    file(result, verdict.slot, {
                                        kind = "stash",
                                        itemID = item.itemID,
                                        link = link,
                                        gain = gain,
                                        atLevel = atLevel,
                                        holderGuid = p.guid,
                                        holderName = p.name,
                                        place = item.place,
                                        carried = isTarget,
                                        age = age,
                                        bankAge = bankAge,
                                    })
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    for _, list in pairs(result) do
        rank(list)
    end

    -- Mats are only computed for craft candidates that survived the cap,
    -- so no name lookups happen for cut candidates.
    for _, list in pairs(result) do
        for _, candidate in ipairs(list) do
            if candidate.kind == "craft" then
                -- Without Mehlo Bags nothing is known about what anybody
                -- holds, so a "0/6" line would be false; skip mats entirely.
                if ctx.holdingsKnown ~= false then
                    candidate.mats = matsFor(ctx, partnerList, candidate.crafterGuid,
                        reagentsOf[candidate], requested)
                end
            end
        end
    end
    return result
end

-- One ForTarget result per valid target; a target with nothing is still
-- listed, with an empty table.
function StashIndex.Build(ctx)
    local targets = StashIndex.Targets(ctx.characters)
    local result = {}
    for _, target in ipairs(targets) do
        result[target.guid] = StashIndex.ForTarget(ctx, target, targets)
    end
    return result
end
