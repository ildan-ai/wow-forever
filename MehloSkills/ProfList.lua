local _, ns = ...

local ProfList = {}

ns.ProfList = ProfList

-- Helpers for building profession rows: color and rank decoding,
-- sorting, stock counting and right hand text. Pure functions only,
-- no frames and no globals, so tests can load this module standalone.

-- A strict weak comparator over known items: rank first, then the
-- case folded name, then the exact name so "apple" and "Apple" still
-- get a fixed order, then the index so equal names keep saved order.
local function sortKnown(items)
    table.sort(items, function(a, b)
        if a.rank ~= b.rank then
            return a.rank < b.rank
        end
        local la = string.lower(a.recipe.name)
        local lb = string.lower(b.recipe.name)
        if la ~= lb then
            return la < lb
        end
        if a.recipe.name ~= b.recipe.name then
            return a.recipe.name < b.recipe.name
        end
        return a.index < b.index
    end)
end

-- One crafts table per recipe: each field is its own Crafts question,
-- and a damaged or missing reagent list gives nil instead of zeros so
-- the caller can tell unknown apart from empty.
local function craftsFor(recipe, memo)
    local bags = ns.Stock.Crafts(recipe.r, function(id)
        return memo(id).bags
    end)
    if bags == nil then
        return nil
    end
    return {
        bags = bags,
        bagsBank = ns.Stock.Crafts(recipe.r, function(id)
            return memo(id).bagsBank
        end) or 0,
        own = ns.Stock.Crafts(recipe.r, function(id)
            return memo(id).own
        end) or 0,
        all = ns.Stock.Crafts(recipe.r, function(id)
            return memo(id).all
        end) or 0,
    }
end

-- The right hand text of a known row: white when bags cover a craft,
-- grey bank/mail text when the viewer's own copies cover one, grey alt
-- text when the shared pool covers one, then a dash when bags were
-- scanned and empty, or a question mark when bags were never scanned.
local function rightText(crafts, index, guid)
    if crafts == nil then
        return ""
    end
    local bagsKnown = ns.Stock.Recorded(index, guid, "bags") == true
    if bagsKnown and crafts.bags > 0 then
        return ns.ProfFormat.Paint("ffffff", crafts.bags .. " from bags")
    elseif crafts.own > 0 then
        if crafts.bagsBank > crafts.bags then
            return ns.ProfFormat.Grey(crafts.own .. " with bank")
        end
        return ns.ProfFormat.Grey(crafts.own .. " with mail")
    elseif crafts.all > 0 then
        return ns.ProfFormat.Grey(crafts.all .. " with alts")
    elseif bagsKnown then
        return ns.ProfFormat.Grey("-")
    end
    return ns.ProfFormat.Grey("?")
end

-- Six digit hex to 0..1 parts, nil on anything that is not exactly six
-- hex digits, so a damaged saved color can never color a row.
local function hexToColor(hex)
    if type(hex) ~= "string" or #hex ~= 6 then
        return nil
    end
    local r, g, b = hex:match("^(%x%x)(%x%x)(%x%x)$")
    if r == nil then
        return nil
    end
    return {
        r = tonumber(r, 16) / 255,
        g = tonumber(g, 16) / 255,
        b = tonumber(b, 16) / 255,
    }
end

-- Difficulty word to sort rank: the easier colors sort first, and any
-- missing or unknown word ranks last so junk never breaks the order.
local function rankOf(word)
    if word == "Orange" then
        return 1
    elseif word == "Yellow" then
        return 2
    elseif word == "Green" then
        return 3
    elseif word == "Grey" then
        return 4
    end
    return 5
end

-- Exposed for part two, which builds Rows on top of these helpers.
local H = {
    hexToColor = hexToColor,
    rankOf = rankOf,
    sortKnown = sortKnown,
    craftsFor = craftsFor,
    rightText = rightText,
}

ProfList.helpers = H

-- The row builder behind Rows, kept separate so the wrapper can catch
-- anything a damaged record throws.
local function build(ctx)
    local empty = { known = {}, unlearned = {}, active = false }
    local profession = ctx.profession
    if type(profession) ~= "table" or type(profession.recipes) ~= "table" then
        return empty
    end
    local index = ctx.index
    -- One memo per Rows call, shared by every recipe, so the index is
    -- walked once no matter how long the recipe list is.
    local memo = nil
    if type(index) == "table" then
        memo = ns.Stock.Memo(index, ctx.guid)
    end
    local H = ProfList.helpers
    local known = {}
    local unlearned = {}
    for i, recipe in ipairs(profession.recipes) do
        if type(recipe) == "table" and type(recipe.name) == "string" then
            if recipe.learned == true then
                local word, hex, stale = ns.RecipePane.Effective(recipe, profession, ctx.difficulty)
                local item = { recipe = recipe, index = i }
                item.rank = H.rankOf(word)
                -- Spelled with ifs so a stale false can never leak into
                -- the color field as a false value.
                if not stale then
                    item.color = H.hexToColor(hex)
                else
                    item.color = nil
                end
                if stale then
                    item.rank = 5
                end
                if memo then
                    item.crafts = H.craftsFor(recipe, memo)
                else
                    item.crafts = nil
                end
                if index then
                    item.right = H.rightText(item.crafts, index, ctx.guid)
                else
                    item.right = ""
                end
                known[#known + 1] = item
            else
                unlearned[#unlearned + 1] = {
                    recipe = recipe,
                    index = i,
                    right = "",
                    rank = 5,
                }
            end
        end
    end
    -- The stock filter only engages when every source it counts was
    -- actually scanned, because an unscanned list cannot prove a
    -- recipe unmakeable. Bags reads only the viewer's bags; bankmail
    -- also reads the viewer's bank; all reads every character's bags
    -- and bank, so one blind bank anywhere holds the filter back.
    local active = false
    local using = ctx.using
    if type(index) == "table" and (using == "bags" or using == "bankmail" or using == "all") then
        if using == "bags" then
            if ns.Stock.Recorded(index, ctx.guid, "bags") == true then
                active = true
            end
        elseif using == "bankmail" then
            if ns.Stock.Recorded(index, ctx.guid, "bags") == true
                and ns.Stock.Recorded(index, ctx.guid, "bank") == true then
                active = true
            end
        else
            -- No guids at all means nothing was scanned anywhere, so
            -- an empty index must not let the all filter hide rows.
            local everyRecorded = false
            if next(ns.Stock.Guids(index)) ~= nil then
                everyRecorded = true
                for _, guid in ipairs(ns.Stock.Guids(index)) do
                    if ns.Stock.Recorded(index, guid, "bags") ~= true
                        or ns.Stock.Recorded(index, guid, "bank") ~= true then
                        everyRecorded = false
                    end
                end
            end
            if everyRecorded then
                active = true
            end
        end
    end
    if active then
        local field = nil
        if using == "bags" then
            field = "bags"
        elseif using == "bankmail" then
            field = "own"
        else
            field = "all"
        end
        local kept = {}
        for _, item in ipairs(known) do
            if item.crafts and item.crafts[field] and item.crafts[field] > 0 then
                kept[#kept + 1] = item
            end
        end
        known = kept
        unlearned = {}
    end
    H.sortKnown(known)
    return { known = known, unlearned = unlearned, active = active }
end

-- Rows builds the display lists for one profession. The whole build
-- runs inside one pcall so damaged saved data answers empty lists
-- instead of breaking the pane.
function ProfList.Rows(ctx)
    if type(ctx) ~= "table" then
        return { known = {}, unlearned = {}, active = false }
    end
    local ok, result = pcall(build, ctx)
    if not ok then
        return { known = {}, unlearned = {}, active = false }
    end
    return result
end

return ProfList
