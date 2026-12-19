local _, ns = ...

local ProfMaterials = {}

ns.ProfMaterials = ProfMaterials

-- The reagent panel for one recipe: a material line per merged reagent,
-- holder lines read from the Stock index, and the shortfall summary.
-- ns.Stock and ns.ProfFormat are read at call time, never at load, so
-- the load order in the toc does not matter and tests can swap them.

-- Run a function behind a pcall and hand back its first answer, or nil
-- when the function is missing or throws. Every call into Stock, the
-- api stubs and ProfFormat goes through here, so a damaged save or a
-- throwing api can never raise out of Build.
local function callSafe(fn, ...)
    if type(fn) ~= "function" then
        return nil
    end
    local ok, value = pcall(fn, ...)
    if not ok then
        return nil
    end
    return value
end

-- A reagent list is usable only when it is a non-empty list of tables
-- each carrying a number id above 0 and a number qty above 0; one bad
-- entry makes the whole list unusable.
local function usableReagents(r)
    if type(r) ~= "table" then
        return false
    end
    local n = 0
    for _, entry in ipairs(r) do
        n = n + 1
        if type(entry) ~= "table"
            or type(entry.id) ~= "number" or entry.id <= 0
            or type(entry.qty) ~= "number" or entry.qty <= 0 then
            return false
        end
    end
    return n > 0
end

-- Merge repeated ids into one entry each, summing the quantities and
-- keeping the order the ids were first seen in.
local function mergeReagents(r)
    local order = {}
    local byId = {}
    for _, entry in ipairs(r) do
        local id = entry.id
        local merged = byId[id]
        if not merged then
            merged = { id = id, need = 0 }
            byId[id] = merged
            order[#order + 1] = merged
        end
        merged.need = merged.need + entry.qty
    end
    return order
end

-- The per item counts for one id, straight from the memo and pcall
-- guarded, or nil when no memo or a damaged answer is around.
local function countsFrom(memo, id)
    local counts = callSafe(memo, id)
    if type(counts) == "table" then
        return counts
    end
    return nil
end

-- The item name, with the placeholder fallback read as pending so the
-- caller can flag the panel.
local function nameFor(api, id)
    local name = callSafe(api.ItemName, id)
    if type(name) == "string" and name ~= "" then
        return name, false
    end
    return "Item " .. id, true
end

-- The non-zero places of one character, in the fixed bags, bank, mail
-- order, written as "bags 14, bank 1". Each part but the logged-in
-- character's own bags carries its own age after the count, so a place
-- with a stamp reads "bank 1 2h" and a stampless place reads "mail 2
-- age unknown"; the own-bags place never carries an age because its
-- count is always current.
local placeOrder = { "bags", "bank", "mail" }

local function placesText(ctx, group)
    local parts = {}
    for _, place in ipairs(placeOrder) do
        local count = group.places[place]
        if type(count) == "number" and count > 0 then
            local part = place .. " " .. count
            if type(ctx.now) == "number"
                and not (group.guid == ctx.loggedGuid and place == "bags") then
                -- Paint first, then check the answer, so a missing
                -- painter can never turn into a concatenation with nil.
                local stamp = group.stamps[place]
                local ageText = "age unknown"
                if type(stamp) == "number" then
                    local age = callSafe(ns.ProfFormat.Age, ctx.now, stamp)
                    if type(age) == "string" then
                        ageText = age
                    end
                end
                local painted = callSafe(ns.ProfFormat.Grey, ageText)
                if type(painted) == "string" then
                    part = part .. " " .. painted
                end
            end
            parts[#parts + 1] = part
        end
    end
    return table.concat(parts, ", ")
end

-- Sort the holder groups so the viewed character leads and the rest
-- follow by display name and then guid.
local function sortGroups(ctx, groups)
    table.sort(groups, function(a, b)
        if a.guid == ctx.guid then
            return b.guid ~= ctx.guid
        end
        if b.guid == ctx.guid then
            return false
        end
        local nameA = callSafe(ns.ProfFormat.NameOf, ctx, a.guid) or a.guid
        local nameB = callSafe(ns.ProfFormat.NameOf, ctx, b.guid) or b.guid
        if nameA ~= nameB then
            return nameA < nameB
        end
        return a.guid < b.guid
    end)
end

-- The holder lines for one reagent: one per character with usable
-- copies, plus a Total line when several characters hold any.
local function addHolders(lines, ctx, id)
    local holders = callSafe(ns.Stock.Holders, ctx.index, id, ctx.guid)
    if type(holders) ~= "table" then
        holders = {}
    end
    local byGuid = {}
    local groups = {}
    for _, holder in ipairs(holders) do
        local guid = holder.guid
        local group = byGuid[guid]
        if not group then
            group = { guid = guid, total = 0, places = {}, stamps = {} }
            byGuid[guid] = group
            groups[#groups + 1] = group
        end
        group.total = group.total + holder.count
        group.places[holder.place] = (group.places[holder.place] or 0) + holder.count
        group.stamps[holder.place] = holder.seen
    end
    if #groups == 0 then
        -- The plain wording claims the item sits nowhere, which is only
        -- honest when every character's bags and bank were scanned; an
        -- unrecorded place might still hold copies, so it hedges. The
        -- index guard covers a damaged ctx, where nothing is known.
        local text = "None on any character"
        if type(ctx.index) ~= "table" then
            text = "None recorded on any character"
        else
            local guids = callSafe(ns.Stock.Guids, ctx.index)
            -- An empty guids list means no character data at all, so
            -- absence is not proven either; it hedges like a damaged
            -- index, because nothing was scanned for anyone.
            if type(guids) ~= "table" or #guids == 0 then
                text = "None recorded on any character"
            else
                for _, guid in ipairs(guids) do
                    local bags = callSafe(ns.Stock.Recorded, ctx.index, guid, "bags")
                    local bank = callSafe(ns.Stock.Recorded, ctx.index, guid, "bank")
                    if bags ~= true or bank ~= true then
                        text = "None recorded on any character"
                    end
                end
            end
        end
        lines[#lines + 1] = {
            kind = "note",
            left = callSafe(ns.ProfFormat.Grey, text),
        }
        return nil
    end
    sortGroups(ctx, groups)
    local sum = 0
    for _, group in ipairs(groups) do
        sum = sum + group.total
        local suffix = ""
        if group.guid == ctx.loggedGuid then
            suffix = " (you)"
        end
        lines[#lines + 1] = {
            kind = "holder",
            left = callSafe(ns.ProfFormat.Who, ctx, group.guid, suffix),
            right = tostring(group.total)
                .. " (" .. placesText(ctx, group) .. ")",
        }
    end
    if #groups > 1 then
        lines[#lines + 1] = { kind = "holder", left = "Total", right = tostring(sum) }
    end
    return nil
end

-- Grey behind a pcall, nil when the painter is missing or throws, so
-- a painted piece can be type checked before it is concatenated.
local function grey(text)
    return callSafe(ns.ProfFormat.Grey, text)
end

-- The names of the other makers, painted, in the order the makers
-- answer listed them.
local function whoList(ctx, guids)
    local names = {}
    if type(guids) ~= "table" then
        return names
    end
    for _, guid in ipairs(guids) do
        names[#names + 1] = callSafe(ns.ProfFormat.Who, ctx, guid)
    end
    return names
end

-- The maker hint for one reagent: when the item is short it says who
-- can craft the missing copies, and when the bags alone fall short of
-- the need it says how many the viewer could craft from their bags.
local function addExtras(lines, ctx, reagentInfo)
    if type(ctx.index) ~= "table" then
        return nil
    end
    local id = reagentInfo.id
    local need = reagentInfo.need
    local shortN = reagentInfo.shortN
    local memo = reagentInfo.memo
    local mk = callSafe(ctx.makers, id)
    if shortN > 0 then
        if type(mk) == "table" and mk.viewerKnows == true then
            local text
            if type(mk.viewerCrafts) == "number" and mk.viewerCrafts > 0 then
                text = "You can make " .. mk.viewerCrafts .. " more from your bags"
            else
                text = "You can make it"
            end
            local others = whoList(ctx, mk.others)
            if #others > 0 then
                text = text .. ". So can " .. callSafe(ns.ProfFormat.Join, others)
            end
            lines[#lines + 1] = { kind = "note", left = text }
        elseif type(mk) == "table" then
            local others = whoList(ctx, mk.others)
            if #others > 0 then
                local joined = callSafe(ns.ProfFormat.Join, others)
                lines[#lines + 1] = { kind = "note", left = joined .. " can make it" }
            end
        end
    elseif type(memo) == "table"
        and type(memo.bags) == "number" and memo.bags < need
        and type(mk) == "table" and mk.viewerKnows == true
        and type(mk.viewerCrafts) == "number" and mk.viewerCrafts > 0 then
        -- Bank copies cover the need, but the bags alone do not, so
        -- crafting more from bags is still a live option for the viewer.
        lines[#lines + 1] = {
            kind = "note",
            left = "You can make " .. mk.viewerCrafts .. " more from your bags",
        }
    end
    if shortN > 0 and type(ctx.ext) == "table" then
        local price = callSafe(ctx.ext.buy, id)
        if type(price) == "table"
            and type(price.unit) == "number" and price.unit > 0
            and price.unit == price.unit and price.unit ~= math.huge
            and price.unit ~= -math.huge then
            local left
            if shortN == 1 then
                left = "Buy it"
            else
                left = "Buy " .. shortN
            end
            if type(ctx.now) == "number" and type(price.seen) == "number" then
                local age = callSafe(ns.ProfFormat.Age, ctx.now, price.seen)
                local painted = grey("(" .. (age or "") .. ")")
                if type(painted) == "string" then
                    left = left .. " " .. painted
                end
            end
            local right = callSafe(ns.ProfFormat.Money, price.unit * shortN)
            if type(right) == "string" then
                lines[#lines + 1] = { kind = "holder", left = left, right = right }
            end
        end
    end
    return nil
end

-- The notes after all reagents: when something is short, name every
-- character whose bank has never been scanned, so the viewer knows
-- which banks to open before trusting the totals.
local function addBankNotes(lines, ctx, anyShort)
    if anyShort ~= true or type(ctx.index) ~= "table" then
        return nil
    end
    local guids = callSafe(ns.Stock.Guids, ctx.index)
    if type(guids) ~= "table" then
        guids = {}
    end
    local missing = {}
    for _, guid in ipairs(guids) do
        local recorded = callSafe(ns.Stock.Recorded, ctx.index, guid, "bank")
        if recorded ~= true then
            missing[#missing + 1] = guid
        end
    end
    if #missing == 0 then
        return nil
    end
    table.sort(missing, function(a, b)
        local nameA = callSafe(ns.ProfFormat.NameOf, ctx, a) or a
        local nameB = callSafe(ns.ProfFormat.NameOf, ctx, b) or b
        if nameA ~= nameB then
            return nameA < nameB
        end
        return a < b
    end)
    if #missing == 1 then
        local guid = missing[1]
        local painted = callSafe(ns.ProfFormat.Who, ctx, guid)
        local owned = grey("'s bank: not recorded yet.")
        if type(painted) == "string" and type(owned) == "string" then
            lines[#lines + 1] = { kind = "note", left = painted .. owned }
        end
        local name = callSafe(ns.ProfFormat.NameOf, ctx, guid)
        local advice = grey("Open the bank on " .. (name or guid) .. " to record it.")
        if type(advice) == "string" then
            lines[#lines + 1] = { kind = "note", left = advice }
        end
        return nil
    end
    local painted = grey("Banks not recorded yet: ")
    local joined = callSafe(ns.ProfFormat.Join, whoList(ctx, missing))
    local closed = grey(".")
    local advice = grey("Open the bank on each one to record it.")
    if type(painted) == "string" and type(joined) == "string"
        and type(closed) == "string" and type(advice) == "string" then
        lines[#lines + 1] = { kind = "note", left = painted .. joined .. closed }
        lines[#lines + 1] = { kind = "note", left = advice }
    end
    return nil
end

-- The body of Build, run inside one pcall so any surprise anywhere
-- still leaves the caller with nil instead of an error.
local function build(ctx)
    local lines = {}
    local short = {}
    local others = false
    local pending = false
    local index = ctx.index
    local hasIndex = type(index) == "table"
    local memo = ctx.memo
    if memo == nil and hasIndex then
        memo = callSafe(ns.Stock.Memo, index, ctx.guid)
    end
    local seenMaterial = false
    for _, reagent in ipairs(mergeReagents(ctx.recipe.r)) do
        local id = reagent.id
        local need = reagent.need
        local name, unknown = nameFor(ctx.api, id)
        if unknown then
            pending = true
        end
        local total = nil
        local counts = nil
        if hasIndex then
            counts = countsFrom(memo, id)
            if counts ~= nil and type(counts.all) == "number" then
                total = counts.all
            end
        end
        local shortN = 0
        if hasIndex and type(total) == "number" and total < need then
            shortN = need - total
        end
        local right
        if not hasIndex then
            -- Without an index nothing is known about stock, so the
            -- need stays plain even when the memo holds numbers.
            right = "need " .. need
        elseif shortN > 0 then
            right = callSafe(ns.ProfFormat.Red, "need " .. need .. ", short " .. shortN)
        else
            right = "need " .. need
        end
        local line = {
            kind = "material",
            left = name,
            right = right,
            itemID = id,
        }
        local icon = callSafe(ctx.api.ItemIcon, id)
        if type(icon) == "number" then
            line.icon = icon
        end
        if seenMaterial then
            line.gap = true
        end
        seenMaterial = true
        lines[#lines + 1] = line
        if hasIndex then
            addHolders(lines, ctx, id)
        end
        if hasIndex then
            -- Holders are walked once more here instead of inside
            -- addHolders, so the flag stays free of Total lines and
            -- part two can rework the holder block without touching it.
            local holders = callSafe(ns.Stock.Holders, index, id, ctx.guid)
            if type(holders) == "table" then
                for _, holder in ipairs(holders) do
                    if holder.guid ~= ctx.guid then
                        others = true
                    end
                end
            end
        end
        if shortN > 0 then
            local have = 0
            if type(total) == "number" then
                have = total
            end
            short[#short + 1] = { id = id, need = need, have = have, short = shortN }
        end
        addExtras(lines, ctx, { id = id, need = need, total = total, shortN = shortN, memo = counts })
    end
    local anyShort = #short > 0
    addBankNotes(lines, ctx, anyShort)
    if not hasIndex then
        lines[#lines + 1] = {
            kind = "note",
            left = callSafe(ns.ProfFormat.Grey, "Install Mehlo Bags to see who has the materials."),
        }
    end
    return {
        lines = lines,
        short = short,
        others = others,
        pending = pending,
        noBags = not hasIndex,
    }
end

--- Build turns a recipe context into the reagent panel lines, or nil
--- when the context or its reagent list is damaged. It never throws.
function ProfMaterials.Build(ctx)
    if type(ctx) ~= "table" then
        return nil
    end
    local recipe = ctx.recipe
    if type(recipe) ~= "table" or not usableReagents(recipe.r) then
        return nil
    end
    local ok, out = pcall(build, ctx)
    if not ok then
        return nil
    end
    return out
end

return ProfMaterials
