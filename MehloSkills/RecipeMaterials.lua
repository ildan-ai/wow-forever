local _, ns = ...

local RecipeMaterials = {}
ns.RecipeMaterials = RecipeMaterials

-- The materials part of a recipe description: per reagent count lines,
-- who holds what, notes about stale records, and how many crafts the
-- reagents allow. A pure module like Stock and Knowers: no frames, no
-- globals, everything read through ns at call time.

-- Color hexes are spelled out here so the wrapped text stays readable
-- and every line keeps the |cff<hex>text|r shape the pane expects.
local GREEN = "40c040"
local RED = "ff4040"
local GREY = "808080"
local DAY = 86400

local function wrap(hex, text)
    return "|cff" .. hex .. text .. "|r"
end

-- Call anything the save or the game api could break on. Every api
-- call goes through here so a damaged save or a throwing ItemName
-- degrades to a plain nil instead of an error.
local function call(fn, ...)
    if type(fn) ~= "function" then
        return nil
    end
    local ok, value = pcall(fn, ...)
    if not ok then
        return nil
    end
    return value
end

-- A count from Stock, or zero when the call failed or said unknown.
local function countOf(fn, ...)
    local value = call(fn, ...)
    if type(value) == "number" then
        return value
    end
    return 0
end

-- The reagent list only counts when every entry is a real reagent:
-- a table with a number id and a positive number quantity. Anything
-- else means the recipe has no usable list at all.
local function reagentsOf(recipe)
    if type(recipe) ~= "table" or type(recipe.r) ~= "table" then
        return nil
    end
    local n = 0
    for _, reagent in ipairs(recipe.r) do
        if type(reagent) ~= "table" or type(reagent.id) ~= "number"
            or type(reagent.qty) ~= "number" or reagent.qty <= 0 then
            return nil
        end
        n = n + 1
    end
    if n == 0 then
        return nil
    end
    return recipe.r
end

-- A character name from the skills save, else the bags save, else the
-- placeholder. Only non-empty strings count as names.
-- The surname joins in because characters can share a first name.
function RecipeMaterials.NameOf(ctx, guid)
    if type(ctx) == "table" and type(guid) == "string" then
        for _, key in ipairs({ "skillsDB", "bagsDB" }) do
            local db = ctx[key]
            if type(db) == "table" and type(db.characters) == "table" then
                local record = db.characters[guid]
                if type(record) == "table" and type(record.name) == "string"
                    and record.name ~= "" then
                    if type(record.surname) == "string" and record.surname ~= "" then
                        return record.name .. " " .. record.surname
                    end
                    return record.name
                end
            end
        end
    end
    return "Unknown"
end

-- A display name for one item id, plus whether the api knew it. The
-- fallback string keeps the line readable when the api is missing.
function RecipeMaterials.ItemName(ctx, id)
    local api = type(ctx) == "table" and ctx.api or nil
    local fn = type(api) == "table" and api.ItemName or nil
    if type(fn) == "function" then
        local ok, name = pcall(fn, id)
        if ok and type(name) == "string" and name ~= "" then
            return name, true
        end
    end
    return "Item " .. tostring(id), false
end

-- The bag index, or nil when Mehlo Bags is absent or the call fails.
-- Both Stock and the db are read at call time, never at load time.
local function bagIndex(ctx)
    if type(ctx.bagsDB) ~= "table" then
        return nil
    end
    local stock = ns.Stock
    if type(stock) ~= "table" then
        return nil
    end
    local index = call(stock.Get, ctx.bagsDB)
    if type(index) == "table" then
        return index
    end
    return nil
end

-- Whether the bags save has a record for one character at all. A
-- missing record means the bags are unknown, not empty. The Known
-- function is read through ns.Stock at call time so load order never
-- matters, and its absence falls back to today's known behaviour.
local function knownBags(index, guid)
    local stock = ns.Stock
    if type(stock) ~= "table" or type(stock.Known) ~= "function" then
        return true
    end
    local known = call(stock.Known, index, guid)
    return known ~= false
end

-- One counted reagent line: colored green when own bags cover it,
-- plain when others alone cover it, red when everyone is short. Green
-- needs a real bags record for the viewer, because an unknown save is
-- not the same as full bags.
local function materialLine(ctx, index, reagent)
    local guid = ctx.guid
    local have = countOf(ns.Stock.TotalCount, index, reagent.id, guid)
    local mine = countOf(ns.Stock.BagCount, index, reagent.id, guid)
    local name, found = RecipeMaterials.ItemName(ctx, reagent.id)
    local text = name .. " " .. tostring(have) .. " / " .. tostring(reagent.qty)
    if knownBags(index, guid) and mine >= reagent.qty then
        text = wrap(GREEN, text)
    elseif have < reagent.qty then
        text = wrap(RED, text)
    end
    return text, found
end

-- Sort key: name ascending, then guid, so the order never depends on
-- table iteration.
local function byNameThenGuid(a, b)
    if a.name ~= b.name then
        return a.name < b.name
    end
    return a.guid < b.guid
end

-- Sort key for holder lines: the viewed character leads, then the
-- others follow by name and guid.
local function byViewerThenName(a, b)
    if a.viewed ~= b.viewed then
        return a.viewed
    end
    return byNameThenGuid(a, b)
end

-- Sum one character's holdings per place. Holders arrive per item and
-- place already filtered for the viewer, so the counts just add up.
local function holderRows(ctx, holders)
    local rows, order = {}, {}
    for _, holder in ipairs(holders) do
        local row = rows[holder.guid]
        if not row then
            row = { guid = holder.guid, name = RecipeMaterials.NameOf(ctx, holder.guid),
                viewed = holder.guid == ctx.guid }
            rows[holder.guid] = row
            order[#order + 1] = row
        end
        row[holder.place] = (row[holder.place] or 0) + holder.count
        -- Bank holders are remembered separately for the stale record
        -- notes, which treat a bank scan differently from a login.
        if holder.place == "bank" then
            row.bankHolder = true
            row.bankSeen = holder.seen
        elseif not row.otherHolder then
            row.otherHolder = true
            row.otherSeen = holder.seen
        end
    end
    table.sort(order, byViewerThenName)
    return order
end

-- The line under a reagent naming who holds some, places in the fixed
-- bags, bank, mail order and only the places actually held.
local function holderLine(rows)
    local parts = {}
    for _, row in ipairs(rows) do
        for _, place in ipairs({ "bags", "bank", "mail" }) do
            local count = row[place]
            if count and count > 0 then
                parts[#parts + 1] = row.name .. " " .. tostring(count) .. " in " .. place
            end
        end
    end
    return "  " .. table.concat(parts, "; ")
end

-- A grey Made by line when the short reagent is something another
-- character can craft. Names ascend so the list reads the same way
-- every time.
local function madeByLine(ctx, itemID)
    local knowers = ns.Knowers
    if type(knowers) ~= "table" then
        return nil
    end
    local index = call(knowers.Get, ctx.skillsDB)
    if type(index) ~= "table" then
        return nil
    end
    local guids = call(knowers.Making, index, itemID)
    if type(guids) ~= "table" or #guids == 0 then
        return nil
    end
    local named = {}
    for _, guid in ipairs(guids) do
        named[#named + 1] = { name = RecipeMaterials.NameOf(ctx, guid), guid = guid }
    end
    table.sort(named, byNameThenGuid)
    local names = {}
    for _, entry in ipairs(named) do
        names[#names + 1] = entry.name
    end
    return "  " .. wrap(GREY, "Made by " .. table.concat(names, ", "))
end

-- How many crafts a count rule allows. Crafts can answer nil for a
-- damaged list, but the list was validated already, so nil prints 0.
local function crafts(ctx, index, reagents, countFn)
    local stock = ns.Stock
    if type(stock) ~= "table" then
        return 0
    end
    local n = call(stock.Crafts, reagents,
        function(id)
            return countOf(stock[countFn], index, id, ctx.guid)
        end)
    if type(n) == "number" then
        return n
    end
    return 0
end

-- The stale record notes, one per character at most. A bank holder
-- decides the bank note first, as today. A fresh bank stamp says
-- nothing on its own but must not hide an old bags or mail stamp, so
-- an old other place still gets the last seen note. The viewed
-- character is included too: an offline character's own bags and mail
-- can be old just like anyone else's, so its counts may be stale.
local function noteFor(row, ctx)
    local now = ctx.now
    if row.bankHolder then
        if row.bankSeen == nil then
            return row.name .. "'s records are undated"
        end
        local age = now - row.bankSeen
        if age >= DAY then
            return row.name .. "'s bank seen " .. tostring(math.floor(age / DAY)) .. " days ago"
        end
        -- A fresh bank scan gives no bank note, but the bags and mail
        -- check below still runs: fresh does not mean the other places
        -- are current too.
    end
    -- No viewed-character exclusion here: the viewed character's own
    -- bags and mail come from its last save too, and that save can be
    -- days old when the character was offline.
    if not row.otherHolder then
        return nil
    end
    if row.otherSeen == nil then
        return row.name .. "'s records are undated"
    end
    local age = now - row.otherSeen
    if age < DAY then
        return nil
    end
    local days = math.floor(age / DAY)
    local span = days == 1 and "1 day ago" or tostring(days) .. " days ago"
    return row.name .. " last seen " .. span
end

-- Older record notes in name order, only when now is a number, and
-- each character once no matter how many reagents they hold.
local function addNotes(lines, rowsByGuid, ctx)
    if type(ctx.now) ~= "number" then
        return
    end
    local rows = {}
    for _, row in pairs(rowsByGuid) do
        rows[#rows + 1] = row
    end
    table.sort(rows, byNameThenGuid)
    for _, row in ipairs(rows) do
        local note = noteFor(row, ctx)
        if note then
            lines[#lines + 1] = wrap(GREY, note)
        end
    end
end

-- The crafts line after a blank line: what own bags allow versus what
-- everyone together allows, or the materials wording when the recipe
-- is not learned yet.
local function addCrafts(lines, ctx, reagents, index)
    local everyone = crafts(ctx, index, reagents, "TotalCount")
    lines[#lines + 1] = ""
    if ctx.recipe.learned == true then
        if knownBags(index, ctx.guid) then
            local own = crafts(ctx, index, reagents, "BagCount")
            lines[#lines + 1] = "Can make: " .. tostring(own) .. " from your bags, "
                .. tostring(everyone) .. " with everyone's"
        else
            -- No record in the bags save means the viewer's own bags
            -- are unknown, not empty, so no own count is claimed.
            lines[#lines + 1] = "Can make: bags not saved for this character, "
                .. tostring(everyone) .. " with everyone's"
        end
    else
        lines[#lines + 1] = "Materials for " .. tostring(everyone) .. " crafts with everyone's"
    end
end

-- The whole materials block. Lines is nil when the recipe has no
-- usable reagent list; pending says a name was missing somewhere.
function RecipeMaterials.Lines(ctx)
    if type(ctx) ~= "table" then
        return nil, false
    end
    local reagents = reagentsOf(ctx.recipe)
    if not reagents then
        return nil, false
    end
    local lines, pending = {}, false
    local index = bagIndex(ctx)
    if not index then
        -- Without Mehlo Bags only plain counts are possible, so the
        -- pane falls back to a needs list plus an install hint.
        lines[#lines + 1] = "Needs:"
        for _, reagent in ipairs(reagents) do
            local name, found = RecipeMaterials.ItemName(ctx, reagent.id)
            if not found then
                pending = true
            end
            lines[#lines + 1] = tostring(reagent.qty) .. " x " .. name
        end
        lines[#lines + 1] = wrap(GREY, "Install Mehlo Bags to see who has the materials.")
        return lines, pending
    end
    local stock = ns.Stock
    local seen = {}
    lines[#lines + 1] = "Materials:"
    for _, reagent in ipairs(reagents) do
        local line, found = materialLine(ctx, index, reagent)
        if not found then
            pending = true
        end
        lines[#lines + 1] = line
        local holders = call(stock.Holders, index, reagent.id, ctx.guid)
        if type(holders) == "table" then
            local rows = holderRows(ctx, holders)
            if #rows > 0 then
                lines[#lines + 1] = holderLine(rows)
            end
            -- Rows merge across reagents so each character keeps every
            -- place they held anything in, and gets one note at most.
            for _, row in ipairs(rows) do
                local kept = seen[row.guid]
                if not kept then
                    seen[row.guid] = row
                else
                    if row.bankHolder then
                        kept.bankHolder = true
                        kept.bankSeen = row.bankSeen
                    end
                    if row.otherHolder and not kept.otherHolder then
                        kept.otherHolder = true
                        kept.otherSeen = row.otherSeen
                    end
                end
            end
        end
        if countOf(ns.Stock.TotalCount, index, reagent.id, ctx.guid) < reagent.qty then
            local made = madeByLine(ctx, reagent.id)
            if made then
                lines[#lines + 1] = made
            end
        end
    end
    addNotes(lines, seen, ctx)
    addCrafts(lines, ctx, reagents, index)
    return lines, pending
end

return RecipeMaterials
