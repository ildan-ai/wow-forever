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

-- Keys of one table come out as a sorted array, so every walk over
-- saved maps stays in a fixed order.
local function sortedKeys(map)
    local keys = {}
    if type(map) ~= "table" then
        return keys
    end
    for k in pairs(map) do
        if type(k) == "string" or type(k) == "number" then
            keys[#keys + 1] = k
        end
    end
    -- Keys can mix numbers and strings in damaged data; the default
    -- sort would throw on that, so order types first, values second.
    table.sort(keys, function(a, b)
        local ta, tb = type(a), type(b)
        if ta ~= tb then
            return ta < tb
        end
        return a < b
    end)
    return keys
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
        if type(e) == "table" and isNum(e.id) and e.id > 0 and isInt(e[qtyKey]) and e[qtyKey] > 0 then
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
                spell = (isNum(e.spell) and e.spell > 0) and e.spell or nil,
                quest = (type(e.quest) == "string" and e.quest ~= "") and e.quest or nil,
                formula = (type(e.formula) == "string" and e.formula ~= "") and e.formula or nil,
                formulaFaction = (type(e.formulaFaction) == "string" and e.formulaFaction ~= "") and e.formulaFaction or nil,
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
    if type(prof) ~= "table" or not isNum(prof.skill) or not isNum(prof.max) or prof.skill < 0 then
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

-- Find the saved recipe record for a route entry. Matching by name comes
-- first because an unlearned recipe bearing the route's own name beats a
-- learned recipe that merely shares the output; matching by output is the
-- fallback when no name matched. A learned match ends the scan at once.
local function firstMatch(list, test)
    local kept = nil
    for _, rec in ipairs(list) do
        if type(rec) == "table" and test(rec) then
            if kept == nil then
                kept = rec
            elseif rec.learned == true and kept.learned ~= true then
                kept = rec
            end
            if kept.learned == true then
                return kept
            end
        end
    end
    return kept
end

local function savedRecipeFor(prof, entry)
    local list = prof.recipes
    if type(list) ~= "table" then
        return nil
    end
    if entry.spell ~= nil then
        local bySpell = firstMatch(list, function(rec)
            return rec.recipeID == entry.spell
        end)
        if bySpell ~= nil then
            return bySpell
        end
    end
    if entry.recipe ~= "" then
        local byName = firstMatch(list, function(rec)
            return rec.name == entry.recipe
        end)
        if byName ~= nil then
            return byName
        end
    end
    if entry.out ~= nil then
        return firstMatch(list, function(rec)
            return rec.out == entry.out
        end)
    end
    return nil
end

local function knownState(prof, saved)
    if type(saved) == "table" then
        if saved.learned == true then
            return "yes"
        end
        return "no"
    end
    if type(prof.recipesSeen) == "number" and prof.recipesSeen > 0 then
        return "no"
    end
    return "unknown"
end

local function yieldFor(saved, from)
    if type(saved) ~= "table" or saved.learned ~= true then
        return nil
    end
    if isNum(saved.trivial) and from >= saved.trivial then
        return "grey"
    end
    local d = saved.diff
    if d == 1 then
        return "yellow"
    elseif d == 2 then
        return "green"
    elseif d == 3 then
        return "grey"
    end
    return nil
end

local function betterEntry(a, b, infoOf)
    local ia = infoOf[a.index]
    local ib = infoOf[b.index]
    if ia.rank ~= ib.rank then
        return ia.rank < ib.rank
    end
    if ia.crafts ~= ib.crafts then
        return ia.crafts > ib.crafts
    end
    return a.index < b.index
end

-- Collect the skill points where coverage can change. Only entry bounds
-- and the range ends matter, so this stays fast even for huge ranges.
local function cutPoints(entries, from, target)
    local set = {}
    local function add(v)
        set[v] = true
    end
    add(from)
    add(target)
    for _, e in ipairs(entries) do
        if e.from > from and e.from < target then
            add(e.from)
        end
        if e.to > from and e.to < target then
            add(e.to)
        end
    end
    local cuts = {}
    for v in pairs(set) do
        cuts[#cuts + 1] = v
    end
    table.sort(cuts)
    return cuts
end

-- A recipe's output count is a fact about the recipe, not about one
-- character, but only characters whose profession window was opened on
-- a newer version carry it. So pool the count from every character's
-- saved copy of the same recipe id, learned or not, keeping the largest
-- count seen. Damaged rows add nothing.
local function makesById(skills)
    local byID = {}
    local chars = type(skills) == "table" and skills.characters or nil
    if type(chars) ~= "table" then
        return byID
    end
    for _, guid in ipairs(sortedKeys(chars)) do
        local record = chars[guid]
        if type(record) == "table" then
            local profs = record.professions
            if type(profs) == "table" then
                for _, profName in ipairs(sortedKeys(profs)) do
                    local prof = profs[profName]
                    if type(prof) == "table" and type(prof.recipes) == "table" then
                        for _, rec in ipairs(prof.recipes) do
                            if type(rec) == "table" and isNum(rec.recipeID)
                                and isNum(rec.makes) and rec.makes >= 1 then
                                local makes = math.floor(rec.makes)
                                local known = byID[rec.recipeID]
                                if known == nil or makes > known then
                                    byID[rec.recipeID] = makes
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    return byID
end

local function chooseSteps(entries, prof, from, target, onHand, knownMakes)
    local steps = {}
    local gaps = {}
    local chosen = {}
    local infoOf = {}
    for _, entry in ipairs(entries) do
        local saved = savedRecipeFor(prof, entry)
        local state = knownState(prof, saved)
        local rank = 1
        if state == "yes" then
            rank = 0
        end
        infoOf[entry.index] = { saved = saved, state = state, rank = rank, crafts = onHand(entry) }
    end
    local cuts = cutPoints(entries, from, target)
    for i = 1, #cuts - 1 do
        local a = cuts[i]
        local b = cuts[i + 1]
        local best = nil
        for _, entry in ipairs(entries) do
            if entry.from <= a and entry.to >= b then
                if best == nil or betterEntry(entry, best, infoOf) then
                    best = entry
                end
            end
        end
        if best == nil then
            local last = gaps[#gaps]
            if last ~= nil and last.to == a then
                last.to = b
            else
                gaps[#gaps + 1] = { from = a, to = b, reason = "no-step" }
            end
        else
            local info = infoOf[best.index]
            local lastStep = steps[#steps]
            if lastStep ~= nil and chosen[#chosen] == best and lastStep.to == a then
                lastStep.to = b
                lastStep.minCrafts = b - lastStep.from
            else
                local recipeID = nil
                if type(info.saved) == "table" and isNum(info.saved.recipeID) then
                    recipeID = info.saved.recipeID
                end
                local own = nil
                if type(info.saved) == "table" and isNum(info.saved.makes) and info.saved.makes >= 1 then
                    own = math.floor(info.saved.makes)
                end
                local pooled = nil
                if recipeID ~= nil then
                    pooled = knownMakes[recipeID]
                end
                -- The larger of the saved count and the pooled count,
                -- or whichever exists, because either alone may undercount.
                local makes = 1
                if own ~= nil and pooled ~= nil then
                    if pooled > own then
                        makes = pooled
                    else
                        makes = own
                    end
                elseif own ~= nil then
                    makes = own
                elseif pooled ~= nil then
                    makes = pooled
                end
                steps[#steps + 1] = {
                    from = a,
                    to = b,
                    recipe = best.recipe,
                    out = best.out,
                    spell = best.spell,
                    quest = best.quest,
                    formula = best.formula,
                    formulaFaction = best.formulaFaction,
                    recipeID = recipeID,
                    startsAt = best.from,
                    minCrafts = b - a,
                    makes = makes,
                    known = info.state,
                    yield = yieldFor(info.saved, a),
                    needs = {},
                }
                chosen[#chosen + 1] = best
            end
        end
    end
    return steps, gaps, chosen
end

local function usableStock(input)
    return type(ns.Stock) == "table" and type(input.stock) == "table"
end

-- Place order mirrors how Stock.Holders sorts rows, so a holder's rows
-- keep bags before bank before mail no matter where they come from.
local PLACE_RANK = { bags = 1, bank = 2, mail = 3 }

-- The ledger mirrors the stock index so a later pass can mark units as
-- spent without touching the caller's data. Rows are filled lazily per
-- item: net-of-bound counts for everyone at first, then the crafter's
-- own view (bound included) on top once loadOwn runs for that item.
local function newLedger(input)
    local ledger = { index = nil, rows = {}, owned = {}, made = {}, used = {} }
    if usableStock(input) then
        ledger.index = input.stock
    end
    return ledger
end

local function sortRows(list)
    table.sort(list, function(a, b)
        if a.guid ~= b.guid then
            return a.guid < b.guid
        end
        return PLACE_RANK[a.place] < PLACE_RANK[b.place]
    end)
end

local function loadRows(ledger, item)
    local list = ledger.rows[item]
    if list ~= nil then
        return list
    end
    list = {}
    ledger.rows[item] = list
    if ledger.index ~= nil then
        for _, h in ipairs(ns.Stock.Holders(ledger.index, item, "")) do
            list[#list + 1] = {
                guid = h.guid,
                place = h.place,
                full = h.count,
                sendable = h.count,
                seen = h.seen,
                usedOwn = 0,
                usedSent = 0,
            }
        end
    end
    return list
end

-- Upgrade a crafter's rows to the own view: the shared pass excluded
-- bound copies, so counts can only grow here, and holders that exist
-- only as bound copies appear for the first time.
local function loadOwn(ledger, item, guid)
    local list = loadRows(ledger, item)
    if ledger.index == nil or ledger.owned[item .. "/" .. guid] then
        return list
    end
    ledger.owned[item .. "/" .. guid] = true
    for _, h in ipairs(ns.Stock.Holders(ledger.index, item, guid)) do
        if h.guid == guid then
            local row = nil
            for _, r in ipairs(list) do
                if r.guid == guid and r.place == h.place then
                    row = r
                    break
                end
            end
            if row ~= nil then
                row.full = h.count
                row.seen = h.seen
            else
                list[#list + 1] = {
                    guid = guid,
                    place = h.place,
                    full = h.count,
                    sendable = 0,
                    seen = h.seen,
                    usedOwn = 0,
                    usedSent = 0,
                }
            end
        end
    end
    sortRows(list)
    return list
end

local function leftFull(row)
    return row.full - row.usedOwn - row.usedSent
end

-- Bound copies belong to the holder alone: own use eats them first,
-- only the spill over past the bound buffer dips into sendable stock,
-- and borrowing from this holder must stop at leftFull.
local function leftSendable(row)
    local bound = row.full - row.sendable
    local left = row.sendable - math.max(0, row.usedOwn - bound) - row.usedSent
    return math.max(0, math.min(left, leftFull(row)))
end

local function noteUsed(ledger, row)
    ledger.used[row.guid .. "/" .. row.place] = {
        guid = row.guid,
        place = row.place,
        seen = row.seen,
    }
end

local function addMade(ledger, guid, item, count)
    local per = ledger.made[item]
    if per == nil then
        per = {}
        ledger.made[item] = per
    end
    per[guid] = (per[guid] or 0) + count
end

-- Spend order: the crafter's own stock first, then its planned crafts,
-- then other characters by guid (rows, then their planned crafts) so
-- the answer does not depend on map iteration order.
local function take(ledger, crafter, item, need)
    local grabs = {}
    local want = math.max(need, 0)
    if want <= 0 then
        return grabs, 0
    end
    local list = loadOwn(ledger, item, crafter)
    for _, row in ipairs(list) do
        if want <= 0 then
            break
        end
        if row.guid == crafter then
            local n = math.min(want, leftFull(row))
            if n > 0 then
                row.usedOwn = row.usedOwn + n
                want = want - n
                grabs[#grabs + 1] = { guid = row.guid, place = row.place, count = n, made = false, seen = row.seen }
                noteUsed(ledger, row)
            end
        end
    end
    local made = ledger.made[item]
    local ownMade = made ~= nil and made[crafter] or 0
    -- ownMade is a number or 0, never false, so and/or is safe here
    if want > 0 and ownMade > 0 then
        local n = math.min(want, ownMade)
        want = want - n
        grabs[#grabs + 1] = { guid = crafter, place = "bags", count = n, made = true, seen = nil }
        -- Take the made units out of the ledger so they cannot be handed out twice.
        made[crafter] = made[crafter] - n
    end
    if want <= 0 then
        return grabs, want
    end
    local guids = {}
    local seenGuid = {}
    local function addGuid(guid)
        if guid ~= crafter and not seenGuid[guid] then
            seenGuid[guid] = true
            guids[#guids + 1] = guid
        end
    end
    for _, row in ipairs(list) do
        addGuid(row.guid)
    end
    if made ~= nil then
        for guid, count in pairs(made) do
            if count > 0 then
                addGuid(guid)
            end
        end
    end
    table.sort(guids)
    for _, guid in ipairs(guids) do
        if want <= 0 then
            break
        end
        for _, row in ipairs(list) do
            if want <= 0 then
                break
            end
            if row.guid == guid then
                local n = math.min(want, leftSendable(row))
                if n > 0 then
                    row.usedSent = row.usedSent + n
                    want = want - n
                    grabs[#grabs + 1] = { guid = row.guid, place = row.place, count = n, made = false, seen = row.seen }
                    noteUsed(ledger, row)
                end
            end
        end
        if want > 0 and made ~= nil and (made[guid] or 0) > 0 then
            local n = math.min(want, made[guid])
            want = want - n
            grabs[#grabs + 1] = { guid = guid, place = "bags", count = n, made = true, seen = nil }
            -- Take the made units out of the ledger so they cannot be handed out twice.
            made[guid] = made[guid] - n
        end
    end
    return grabs, want
end

-- Read-only view of what take would find: the crafter's full stock and
-- planned output plus the sendable part of everyone else's, summed in a
-- stable order because addition of numbers does not care about it.
local function available(ledger, crafter, item)
    local list = loadOwn(ledger, item, crafter)
    local total = 0
    for _, row in ipairs(list) do
        if row.guid == crafter then
            total = total + leftFull(row)
        else
            total = total + leftSendable(row)
        end
    end
    local made = ledger.made[item]
    if made ~= nil then
        for _, count in pairs(made) do
            total = total + count
        end
    end
    return total
end

-- Crafts the crafter can start right now: the tightest reagent bounds
-- the batch, floored, since partial crafts make nothing.
local function craftsFrom(ledger, crafter, reagents)
    if #reagents == 0 then
        return 0
    end
    local best = nil
    for _, r in ipairs(reagents) do
        local c = math.floor(available(ledger, crafter, r.id) / r.n)
        if best == nil or c < best then
            best = c
        end
    end
    return best
end

-- A price stays usable for three days, the same window Mehlo Market
-- calls a price recent; older prices are reported but not summed.
local RECENT_SECONDS = 259200

local function guidName(skills, guid)
    local chars = type(skills) == "table" and skills.characters or nil
    local record = type(chars) == "table" and chars[guid] or nil
    return displayName(record, guid)
end

-- A craft that needs a craft that needs a craft stops here.
local MAX_CRAFT_DEPTH = 6

-- Build the maker index from saved skills: which known recipe makes
-- which item, in which quantity. Guarded field by field because the
-- saved data may be damaged.
local function buildMakers(skills)
    local makers = {}
    local known = makesById(skills)
    local chars = type(skills) == "table" and skills.characters or nil
    if type(chars) ~= "table" then
        return makers
    end
    for _, guid in ipairs(sortedKeys(chars)) do
        -- Only string guids can be makers, so the maker sort never
        -- compares two numeric-keyed or mixed-key characters with <.
        if type(guid) == "string" then
        local record = chars[guid]
        if type(record) == "table" then
            local profs = record.professions
            if type(profs) == "table" then
                for _, profName in ipairs(sortedKeys(profs)) do
                    local prof = profs[profName]
                    if type(prof) == "table" and type(prof.recipes) == "table" then
                        for _, rec in ipairs(prof.recipes) do
                            if type(rec) == "table" and rec.learned == true
                                and isNum(rec.out) and rec.out > 0
                                and isNum(rec.recipeID) then
                                local r = cleanReagents(rec.r, "qty")
                                if #r > 0 then
                                    local selfFed = false
                                    for _, reagent in ipairs(r) do
                                        if reagent.id == rec.out then
                                            selfFed = true
                                        end
                                    end
                                    if not selfFed then
                                        local own = nil
                                        if isNum(rec.makes) and rec.makes >= 1 then
                                            own = math.floor(rec.makes)
                                        end
                                        local pooled = known[rec.recipeID]
                                        -- The larger of the saved count and the pooled count,
                                        -- or whichever exists, because either alone may undercount.
                                        local makes = 1
                                        if own ~= nil and pooled ~= nil then
                                            if pooled > own then
                                                makes = pooled
                                            else
                                                makes = own
                                            end
                                        elseif own ~= nil then
                                            makes = own
                                        elseif pooled ~= nil then
                                            makes = pooled
                                        end
                                        local recipe = ""
                                        if type(rec.name) == "string" then
                                            recipe = rec.name
                                        end
                                        local list = makers[rec.out]
                                        if list == nil then
                                            list = {}
                                            makers[rec.out] = list
                                        end
                                        list[#list + 1] = {
                                            guid = guid,
                                            recipe = recipe,
                                            recipeID = rec.recipeID,
                                            r = r,
                                            makes = makes,
                                        }
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
        end
    end
    for _, list in pairs(makers) do
        table.sort(list, function(a, b)
            if a.guid ~= b.guid then
                return a.guid < b.guid
            end
            return a.recipeID < b.recipeID
        end)
    end
    return makers
end

local function newContext(input, result, ledger)
    return {
        skills = input.skills,
        result = result,
        ledger = ledger,
        shorts = {},
        learnIndex = {},
        sendIndex = {},
        wants = {},
        makers = buildMakers(input.skills),
        craftIndex = {},
        visiting = {},
        loops = {},
    }
end

local function addShort(ctx, item, count)
    ctx.shorts[item] = (ctx.shorts[item] or 0) + count
end

-- Wants are appended in pick order, so an entry per pick can be found
-- by scanning instead of keyed lookup.
local function addWant(ctx, item, pickIndex, guid, want, got, made)
    local list = ctx.wants[item]
    if list == nil then
        list = {}
        ctx.wants[item] = list
    end
    for _, entry in ipairs(list) do
        if entry.pick == pickIndex then
            entry.want = entry.want + want
            entry.got = entry.got + got
            entry.made = entry.made + made
            return
        end
    end
    list[#list + 1] = { pick = pickIndex, guid = guid, want = want, got = got, made = made }
end

local function addSend(ctx, toGuid, item, grab)
    local list = ctx.result.sendNow
    if grab.made then
        list = ctx.result.sendAfter
    end
    local prefix = "n"
    if grab.made then
        prefix = "a"
    end
    local key = prefix .. "/" .. grab.guid .. "/" .. toGuid .. "/" .. item .. "/" .. grab.place
    local entry = ctx.sendIndex[key]
    if entry ~= nil then
        entry.count = entry.count + grab.count
        return
    end
    entry = {
        from = grab.guid,
        fromName = guidName(ctx.skills, grab.guid),
        to = toGuid,
        toName = guidName(ctx.skills, toGuid),
        item = item,
        count = grab.count,
        place = grab.place,
        seen = grab.seen,
    }
    list[#list + 1] = entry
    ctx.sendIndex[key] = entry
end

local function takeFor(ctx, crafter, item, need)
    local grabs, short = take(ctx.ledger, crafter, item, need)
    for _, grab in ipairs(grabs) do
        if grab.guid ~= crafter then
            addSend(ctx, crafter, item, grab)
        end
    end
    return grabs, short
end

-- Pick who crafts an item: the requester when it can, else the first
-- maker in the stable maker order.
local function pickMaker(ctx, item, requester)
    local list = ctx.makers[item]
    if list == nil then
        return nil
    end
    for _, maker in ipairs(list) do
        if maker.guid == requester then
            return maker
        end
    end
    return list[1]
end

-- One craft entry per maker and requester pair, grown by count when
-- the same pair plans more of the same item.
local function addCraft(ctx, maker, item, crafts, requester, count)
    local key = maker.guid .. "/" .. maker.recipeID .. "/" .. requester
    local entry = ctx.craftIndex[key]
    if entry ~= nil then
        entry.crafts = entry.crafts + crafts
        entry.count = entry.count + count
        return
    end
    entry = {
        guid = maker.guid,
        name = guidName(ctx.skills, maker.guid),
        recipe = maker.recipe,
        recipeID = maker.recipeID,
        out = item,
        crafts = crafts,
        makes = maker.makes,
        forGuid = requester,
        forName = guidName(ctx.skills, requester),
        count = count,
    }
    ctx.result.craft[#ctx.result.craft + 1] = entry
    ctx.craftIndex[key] = entry
end

-- Plan a craft for a shortage. Returns what is still short after the
-- planned batch, which is all of short when nothing could be planned.
local function craftFor(ctx, requester, item, short, depth)
    local maker = pickMaker(ctx, item, requester)
    if maker == nil or depth > MAX_CRAFT_DEPTH then
        return short
    end
    if ctx.visiting[item] then
        ctx.loops[item] = true
        return short
    end
    ctx.visiting[item] = true
    local crafts = math.ceil(short / maker.makes)
    for _, reagent in ipairs(maker.r) do
        local _, left = takeFor(ctx, maker.guid, reagent.id, crafts * reagent.n)
        if left > 0 then
            left = craftFor(ctx, maker.guid, reagent.id, left, depth + 1)
        end
        if left > 0 then
            addShort(ctx, reagent.id, left)
        end
    end
    ctx.visiting[item] = nil
    addCraft(ctx, maker, item, crafts, requester, short)
    addMade(ctx.ledger, maker.guid, item, crafts * maker.makes)
    local _, left = takeFor(ctx, requester, item, short)
    return left
end

-- Spend the pick's stock step by step in pick order. Units made by an
-- earlier step stay available to later steps and later picks.
local function useStock(ctx, pickIndex, pick, chosen)
    for k, step in ipairs(pick.steps) do
        local entry = chosen[k]
        for _, reagent in ipairs(entry.r) do
            local need = step.minCrafts * reagent.n
            local grabs, short = takeFor(ctx, pick.guid, reagent.id, need)
            local got = 0
            for _, grab in ipairs(grabs) do
                if not grab.made then
                    got = got + grab.count
                end
            end
            local left = short
            if short > 0 then
                left = craftFor(ctx, pick.guid, reagent.id, short, 1)
            end
            local made = 0
            for _, grab in ipairs(grabs) do
                if grab.made then
                    made = made + grab.count
                end
            end
            step.needs[#step.needs + 1] = { item = reagent.id, need = need, short = short, crafted = short - left }
            -- Units the planned craft covers right after the stock take
            -- count as made for the contested report; got stays real stock.
            addWant(ctx, reagent.id, pickIndex, pick.guid, need, got, made + (short - left))
            if left > 0 then
                addShort(ctx, reagent.id, left)
            end
        end
        if entry.out ~= nil then
            addMade(ctx.ledger, pick.guid, entry.out, step.minCrafts * step.makes)
        end
    end
end

local function finishBuys(ctx, input)
    local items = {}
    for item in pairs(ctx.shorts) do
        items[#items + 1] = item
    end
    table.sort(items)
    for _, item in ipairs(items) do
        local n = ctx.shorts[item]
        local ok, p = false, nil
        if type(input.price) == "function" then
            ok, p = pcall(input.price, item)
        end
        local usable = ok and type(p) == "table" and isNum(p.unit) and p.unit > 0
        if not usable then
            ctx.result.unpriced[#ctx.result.unpriced + 1] = { item = item, count = n }
            ctx.result.leftOut = ctx.result.leftOut + 1
        else
            local seen = nil
            if isNum(p.seen) then
                seen = p.seen
            end
            local age = nil
            if isNum(input.now) and seen ~= nil then
                age = input.now - seen
            end
            local old = age ~= nil and age > RECENT_SECONDS
            local entry = {
                item = item,
                count = n,
                unit = p.unit,
                total = p.unit * n,
                seen = seen,
                age = age,
                old = old,
            }
            ctx.result.buy[#ctx.result.buy + 1] = entry
            if old then
                ctx.result.leftOut = ctx.result.leftOut + 1
            else
                ctx.result.buyTotal = ctx.result.buyTotal + entry.total
            end
            if seen ~= nil and (ctx.result.oldestPrice == nil or seen < ctx.result.oldestPrice) then
                ctx.result.oldestPrice = seen
            end
        end
    end
end

-- One learn entry per guid, profession and recipe, in pick order;
-- a recipe seen at several steps is reported once at its first start.
local function addLearn(ctx, pick)
    for _, step in ipairs(pick.steps) do
        if step.known ~= "yes" then
            local key = pick.guid .. "/" .. pick.profession .. "/" .. step.recipe .. "/" .. tostring(step.out)
            if not ctx.learnIndex[key] then
                ctx.learnIndex[key] = true
                ctx.result.learn[#ctx.result.learn + 1] = {
                    guid = pick.guid,
                    name = pick.name,
                    profession = pick.profession,
                    recipe = step.recipe,
                    atSkill = step.startsAt,
                    known = step.known,
                }
            end
        end
    end
end

-- The first pick in order that found units in stock wins an item; every
-- later pick that still came up short is listed against it.
local function buildContested(ctx)
    for _, item in ipairs(sortedKeys(ctx.wants)) do
        local list = ctx.wants[item]
        local firstAt = nil
        for i, entry in ipairs(list) do
            if entry.got > 0 then
                firstAt = i
                break
            end
        end
        if firstAt ~= nil then
            local first = list[firstAt]
            for i = firstAt + 1, #list do
                local e = list[i]
                if e.got < e.want then
                    ctx.result.contested[#ctx.result.contested + 1] = {
                        item = item,
                        first = {
                            pick = first.pick,
                            guid = first.guid,
                            name = guidName(ctx.skills, first.guid),
                            got = first.got,
                        },
                        later = {
                            pick = e.pick,
                            guid = e.guid,
                            name = guidName(ctx.skills, e.guid),
                            wanted = e.want,
                            got = e.got,
                            made = e.made,
                            -- Units not covered by stock or planned crafts.
                            short = math.max(0, e.want - e.got - e.made),
                            lost = e.want - e.got,
                        },
                    }
                end
            end
        end
    end
end

-- The oldest stamped record dates the stock the plan trusted, and
-- unstamped records are listed apart because their age cannot be judged.
local function buildAges(ctx)
    for _, key in ipairs(sortedKeys(ctx.ledger.used)) do
        local u = ctx.ledger.used[key]
        if isNum(u.seen) then
            if ctx.result.oldest == nil or u.seen < ctx.result.oldest.seen then
                ctx.result.oldest = {
                    seen = u.seen,
                    guid = u.guid,
                    name = guidName(ctx.skills, u.guid),
                    place = u.place,
                }
            end
        else
            ctx.result.undated[#ctx.result.undated + 1] = {
                guid = u.guid,
                name = guidName(ctx.skills, u.guid),
                place = u.place,
            }
        end
    end
end

-- Bank counts are only trusted for characters whose bank was scanned;
-- the rest are reported so the caller knows which records may be stale.
local function buildBanks(ctx, input)
    if type(input.banks) ~= "table" then
        return
    end
    local chars = type(ctx.skills) == "table" and ctx.skills.characters or nil
    if type(chars) ~= "table" then
        return
    end
    for _, guid in ipairs(sortedKeys(chars)) do
        if type(guid) == "string" and type(chars[guid]) == "table" and input.banks[guid] ~= true then
            ctx.result.banksUnrecorded[#ctx.result.banksUnrecorded + 1] = {
                guid = guid,
                name = guidName(ctx.skills, guid),
            }
        end
    end
end

-- Sends sort by route, then by where the units sit, so the list reads
-- the same no matter how the ledger grew.
local function sortSends(list)
    table.sort(list, function(a, b)
        if a.from ~= b.from then
            return a.from < b.from
        end
        if a.to ~= b.to then
            return a.to < b.to
        end
        if a.item ~= b.item then
            return a.item < b.item
        end
        return PLACE_RANK[a.place] < PLACE_RANK[b.place]
    end)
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

-- Fill route gaps with gathering steps from GatherData, if it offers
-- coverage for this profession. Steps gathered here never reach
-- useStock or addLearn: this runs after both.
local function fillGathering(good, record)
    local gather = ns.GatherData
    if type(gather) ~= "table" or not gather.Has(good.profession) then
        return
    end
    local faction = record.faction
    local level = record.level
    local left = {}
    for _, gap in ipairs(good.gaps) do
        local steps, gaps = gather.Steps(good.profession, gap.from, gap.to, faction, level)
        for _, step in ipairs(steps) do
            good.steps[#good.steps + 1] = step
        end
        for _, g in ipairs(gaps) do
            left[#left + 1] = g
        end
    end
    good.gaps = left
    table.sort(good.steps, function(x, y)
        return x.from < y.from
    end)
end

function Plan.Build(input)
    if type(input) ~= "table" then
        input = {}
    end
    local result = newResult(input)
    local ledger = newLedger(input)
    local ctx = newContext(input, result, ledger)
    local picks = type(input.picks) == "table" and input.picks or {}
    local knownMakes = makesById(input.skills)
    for i, pick in ipairs(picks) do
        local info, reason = checkPick(input.skills, pick)
        if reason then
            result.picks[i] = badPick(pick, info, reason)
        else
            local good = newPick(pick, info)
            local entries = entriesFor(input.steps, pick.profession)
            if #entries == 0 then
                good.noSteps = not (type(ns.GatherData) == "table" and ns.GatherData.Has(pick.profession) == true)
                if good.target > good.from then
                    good.gaps = { { from = good.from, to = good.target, reason = "no-step" } }
                end
            else
                local steps, gaps, chosen = chooseSteps(entries, info.prof, good.from, good.target, function(entry)
                    return craftsFrom(ledger, pick.guid, entry.r)
                end, knownMakes)
                good.steps = steps
                good.gaps = gaps
                useStock(ctx, i, good, chosen)
                addLearn(ctx, good)
            end
            for _, step in ipairs(good.steps) do
                if step.formulaFaction ~= nil and step.formulaFaction ~= info.record.faction then
                    step.formula = nil
                end
            end
            fillGathering(good, info.record)
            result.picks[i] = good
        end
    end
    finishBuys(ctx, input)
    buildContested(ctx)
    buildAges(ctx)
    buildBanks(ctx, input)
    sortSends(result.sendNow)
    sortSends(result.sendAfter)
    result.loops = sortedKeys(ctx.loops)
    return result
end

return Plan
