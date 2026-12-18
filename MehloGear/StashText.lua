-- Pure text for the hover lines about stash and craft candidates: no
-- client API here, only the exact strings and colors the tooltip draws,
-- so the wording can be checked without the game running.

local _, ns = ...

local StashText = {}
ns.StashText = StashText

-- Same palette as the tooltip: green marks an upgrade line, grey a note.
local GREEN = { r = 0, g = 0.8, b = 0 }
local GREY = { r = 0.6, g = 0.6, b = 0.6 }

-- One rendered line, colored from the palette it was built with.
local function line(text, color)
    return { text = text, r = color.r, g = color.g, b = color.b }
end

-- The name the line opens with: the link when there is one, else the
-- bare item id, because an unlinked id is still better than nothing.
local function itemText(c)
    if type(c.link) == "string" then
        return c.link
    end
    return "item " .. tostring(c.itemID)
end

-- The gain part, plus the level part when the candidate names one.
-- Rounding is half-up so 0.085 reads as +9%, and a rounded gain of
-- 100 or more stops being a percentage at all.
local function gainText(gain, atLevel)
    local parts = {}
    if type(gain) == "number" then
        local r = math.floor(gain * 100 + 0.5)
        if r >= 100 then
            parts[#parts + 1] = "far better"
        else
            parts[#parts + 1] = "+" .. r .. "%"
        end
    else
        parts[#parts + 1] = "for the empty slot"
    end
    if type(atLevel) == "number" then
        parts[#parts + 1] = "at " .. atLevel
    end
    return table.concat(parts, " ")
end

-- The age note phrasing: whole days only, singular for exactly one.
local function agoText(seconds)
    local days = math.floor(seconds / 86400)
    if days == 1 then
        return "1 day ago"
    end
    return days .. " days ago"
end

-- Join the rendered pieces with one separator, empty list to "".
local function join(list, sep)
    local parts = {}
    for i = 1, #list do
        parts[#parts + 1] = tostring(list[i])
    end
    return table.concat(parts, sep)
end

-- Where a stash candidate sits: carried items speak in the player's
-- own voice, everything else names the holder and the place.
local function stashWhere(c)
    if c.carried then
        if c.place == "bank" then
            return "in your bank"
        end
        return "already in your bags"
    end
    return c.holderName .. "'s " .. tostring(c.place)
end

-- The main line for one stash candidate, then the age note when the
-- item sat still long enough to be doubted (a day or more). The bank
-- scan note, when fresh enough to show, takes precedence over the
-- last seen note.
local function stashLines(c, out)
    out[#out + 1] = line("Better in your stash: " .. itemText(c)
        .. " - " .. stashWhere(c) .. ", " .. gainText(c.gain, c.atLevel), GREEN)
    if type(c.bankAge) == "number" and c.bankAge >= 86400 then
        out[#out + 1] = line(c.holderName .. "'s bank seen " .. agoText(c.bankAge), GREY)
    elseif type(c.age) == "number" and c.age >= 86400 then
        out[#out + 1] = line(c.holderName .. " last seen " .. agoText(c.age)
            .. ", bank may be older", GREY)
    end
end

-- The "have/need name" part of one mats entry, with the item id
-- standing in when the material never got a name.
local function matBase(entry)
    local name
    if type(entry.name) == "string" then
        name = entry.name
    else
        name = "item " .. tostring(entry.id)
    end
    return tostring(entry.have) .. "/" .. tostring(entry.need) .. " " .. name
end

-- The parenthesised list of other places a missing material sits,
-- empty string when it is all in the crafter's hands already.
local function matExtra(entry)
    if type(entry.elsewhere) ~= "table" or #entry.elsewhere == 0 then
        return ""
    end
    local groups = {}
    for i = 1, #entry.elsewhere do
        local spot = entry.elsewhere[i]
        if type(spot) == "table" then
            groups[#groups + 1] = tostring(spot.count) .. " in "
                .. spot.holderName .. "'s " .. tostring(spot.place)
        end
    end
    return " (" .. join(groups, ", ") .. ")"
end

-- The main line for one craft candidate, then the mats note only when
-- there is at least one material to report.
local function craftLines(c, out)
    out[#out + 1] = line(c.crafterName .. " can make: " .. itemText(c)
        .. " " .. gainText(c.gain, c.atLevel), GREEN)
    if type(c.mats) == "table" and #c.mats > 0 then
        local entries = {}
        for i = 1, #c.mats do
            local entry = c.mats[i]
            if type(entry) == "table" then
                entries[#entries + 1] = matBase(entry) .. matExtra(entry)
            end
        end
        if #entries > 0 then
            out[#out + 1] = line("mats: " .. join(entries, ", "), GREY)
        end
    end
end

-- The lines for an array of candidates, in candidate order, each
-- candidate's notes directly after its main line. Anything that is not
-- a table, or an entry that is not a table, or a kind this file does
-- not know, contributes nothing.
function StashText.Lines(candidates)
    local out = {}
    if type(candidates) ~= "table" then
        return out
    end
    for i = 1, #candidates do
        local c = candidates[i]
        if type(c) == "table" then
            if c.kind == "stash" then
                stashLines(c, out)
            elseif c.kind == "craft" then
                craftLines(c, out)
            end
        end
    end
    return out
end
