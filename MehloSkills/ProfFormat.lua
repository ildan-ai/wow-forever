-- Formatting helpers for professions: age buckets, money strings, class
-- colors and painted character names. Pure functions only, no frames and
-- no globals, because this module is loaded by tests outside the game too.

local _, ns = ...

local ProfFormat = {}

ns.ProfFormat = ProfFormat

-- Color hexes kept as constants so the tests and callers agree on them.
local GREY_HEX = "808080"
local RED_HEX = "ff4040"
local UNKNOWN_HEX = "ffffff"

-- Money icons are escape sequences; the backslashes are single in the
-- real text and doubled only here in the Lua source.
local GOLD_ICON = "|TInterface\\MoneyFrame\\UI-GoldIcon:0:0:2:0|t"
local SILVER_ICON = "|TInterface\\MoneyFrame\\UI-SilverIcon:0:0:2:0|t"
local COPPER_ICON = "|TInterface\\MoneyFrame\\UI-CopperIcon:0:0:2:0|t"

-- Class token to hex, the standard player class colors.
local CLASS_HEXES = {
    WARRIOR = "c79c6e",
    PALADIN = "f58cba",
    HUNTER = "abd473",
    ROGUE = "fff569",
    PRIEST = "ffffff",
    SHAMAN = "0070de",
    MAGE = "69ccf0",
    WARLOCK = "9482c9",
    DRUID = "ff7d0a",
}

-- Age buckets flip on exact second counts, so the boundaries live here.
-- A future seen time must read as just now, never a negative span.
local SECOND = 1
local MINUTE = 60
local HOUR = 60 * MINUTE
local DAY = 24 * HOUR

--- Age returns how long ago seen happened relative to now, or nil when
--- either stamp is missing or not a number.
function ProfFormat.Age(now, seen)
    if type(now) ~= "number" or type(seen) ~= "number" then
        return nil
    end
    local delta = now - seen
    if delta < MINUTE then
        -- Covers negative deltas too: a future seen time is just now.
        return "just now"
    end
    if delta < HOUR then
        return math.floor(delta / MINUTE) .. "m ago"
    end
    if delta < DAY then
        return math.floor(delta / HOUR) .. "h ago"
    end
    return math.floor(delta / DAY) .. "d ago"
end

--- Money turns a copper amount into gold, silver and copper parts, only
--- the non-zero ones, or nil for anything that has no money string:
--- non-numbers, nan, the infinities, zero, negatives. Whole positive
--- amounts of one copper or more render as today; fractional amounts
--- round to the nearest whole copper, so market unit prices, which are
--- fractions of a copper by design, still render instead of vanishing.
function ProfFormat.Money(copper)
    if type(copper) ~= "number" then
        return nil
    end
    -- Non-finite numbers have no money string: nan and the infinities.
    if copper ~= copper or copper == math.huge or copper == -math.huge then
        return nil
    end
    if copper <= 0 then
        -- Zero and negatives have no parts to show.
        return nil
    end
    local total = math.max(1, math.floor(copper + 0.5))
    local gold = math.floor(total / 10000)
    local silver = math.floor((total % 10000) / 100)
    local part = total % 100
    local pieces = {}
    if gold > 0 then
        pieces[#pieces + 1] = gold .. " " .. GOLD_ICON
    end
    if silver > 0 then
        pieces[#pieces + 1] = silver .. " " .. SILVER_ICON
    end
    if part > 0 then
        pieces[#pieces + 1] = part .. " " .. COPPER_ICON
    end
    return table.concat(pieces, " ")
end

--- Paint wraps text in a color escape. Bad inputs fall back to tostring
--- so the caller never has to guard, and nil text gives the empty string.
function ProfFormat.Paint(hex, text)
    if text == nil then
        return ""
    end
    if type(hex) ~= "string" then
        return tostring(text)
    end
    if type(text) ~= "string" then
        text = tostring(text)
    end
    return "|cff" .. hex .. text .. "|r"
end

--- Grey paints with the fixed grey hex.
function ProfFormat.Grey(text)
    return ProfFormat.Paint(GREY_HEX, text)
end

--- Red paints with the fixed red hex.
function ProfFormat.Red(text)
    return ProfFormat.Paint(RED_HEX, text)
end

--- ClassHex maps a class token to its color hex, with white for any
--- unknown, nil or non string token.
function ProfFormat.ClassHex(class)
    if type(class) ~= "string" then
        return UNKNOWN_HEX
    end
    local hex = CLASS_HEXES[class]
    -- Plain nil check: the hexes are strings, never false, so no
    -- `x and v or nil` trap is needed here.
    if hex == nil then
        return UNKNOWN_HEX
    end
    return hex
end

--- ClassOf looks a guid up in skillsDB first and bagsDB second, and
--- gives nil for junk of every shape instead of raising. A pcall keeps
--- a damaged save from throwing during the index.
local function recordFor(ctx, guid)
    if type(ctx) ~= "table" or type(guid) ~= "string" then
        return nil
    end
    local skills = ctx.skillsDB
    if type(skills) == "table" and type(skills.characters) == "table" then
        local record = skills.characters[guid]
        if type(record) == "table" then
            return record
        end
    end
    local bags = ctx.bagsDB
    if type(bags) == "table" and type(bags.characters) == "table" then
        local record = bags.characters[guid]
        if type(record) == "table" then
            return record
        end
    end
    return nil
end

--- ClassOf gives the class token for a guid, or nil when nothing holds
--- a string class for it.
function ProfFormat.ClassOf(ctx, guid)
    local record = recordFor(ctx, guid)
    if record == nil then
        return nil
    end
    if type(record.class) ~= "string" then
        return nil
    end
    return record.class
end

--- NameOf gives the display name for a guid, joining the surname only
--- when it is a non-empty string, and Unknown when nothing is found.
function ProfFormat.NameOf(ctx, guid)
    local record = recordFor(ctx, guid)
    if record == nil then
        return "Unknown"
    end
    if type(record.name) ~= "string" then
        return "Unknown"
    end
    if type(record.surname) == "string" and record.surname ~= "" then
        return record.name .. " " .. record.surname
    end
    return record.name
end

--- Who paints the display name in the class color, with any suffix kept
--- inside the closing escape, and Unknown for a missing record.
function ProfFormat.Who(ctx, guid, suffix)
    local text = ProfFormat.NameOf(ctx, guid)
    if suffix == nil then
        suffix = ""
    elseif type(suffix) ~= "string" then
        suffix = tostring(suffix)
    end
    return ProfFormat.Paint(ProfFormat.ClassHex(ProfFormat.ClassOf(ctx, guid)), text .. suffix)
end

--- Join is a plain table.concat with the comma separator.
function ProfFormat.Join(list)
    if type(list) ~= "table" then
        return ""
    end
    return table.concat(list, ", ")
end

return ProfFormat
