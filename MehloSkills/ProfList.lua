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

-- Rows goes here

return ProfList
