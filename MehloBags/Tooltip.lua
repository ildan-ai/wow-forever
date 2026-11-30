local _, ns = ...

local Data = ns.Data

local Tooltip = {}
ns.Tooltip = Tooltip

local BREAKDOWN_ORDER = { "bags", "bank", "mail", "equipped" }

-- Group thousands only when the client API exists, read at call time
-- so loading and tests never touch it first.
local function formatCount(n)
    if n >= 1000 and type(_G.BreakUpLargeNumbers) == "function" then
        return tostring(_G.BreakUpLargeNumbers(n))
    end
    return tostring(n)
end

-- Build "15 (bags 10, bank 5)" style text; every nonzero part names
-- its place, and nobody holding it is just the total.
local function breakdownText(row)
    local parts = {}
    for index = 1, #BREAKDOWN_ORDER do
        local where = BREAKDOWN_ORDER[index]
        local count = row[where]
        if type(count) == "number" and count > 0 then
            parts[#parts + 1] = where .. " " .. formatCount(count)
        end
    end
    if #parts == 0 then
        return formatCount(row.total)
    end
    return formatCount(row.total) .. " (" .. table.concat(parts, ", ") .. ")"
end

-- Class color for a class token, read lazily so this file loads
-- and tests run before the client API exists. nil means white.
local function classColorOf(token)
    local color = _G.C_ClassColor and _G.C_ClassColor.GetClassColor(token)
    if color and color.r then
        return color.r, color.g, color.b
    end
    return nil
end

-- One line per character holding itemID, plus a grand total line
-- when two or more characters hold it. Pure: no WoW API calls,
-- colors come from the injected classColorOf (nil means white).
function Tooltip.Lines(db, itemID, classColor)
    if type(classColor) ~= "function" then
        classColor = nil
    end
    local rows, grandTotal = Data.CountItem(db, itemID)
    local characters = type(db) == "table" and type(db.characters) == "table" and db.characters or nil
    local lines = {}
    for _, row in ipairs(rows) do
        local token = nil
        local record = characters and characters[row.guid]
        if type(record) == "table" and type(record.class) == "string" then
            token = record.class
        end
        local r, g, b = 1, 1, 1
        if token and classColor then
            local colorR, colorG, colorB = classColor(token)
            if colorR then
                r, g, b = colorR, colorG, colorB
            end
        end
        lines[#lines + 1] = {
            left = row.name,
            right = breakdownText(row),
            r = r,
            g = g,
            b = b,
        }
    end
    if #rows >= 2 then
        lines[#lines + 1] = {
            left = "Total",
            right = formatCount(grandTotal),
            r = 1,
            g = 1,
            b = 1,
        }
    end
    return lines
end

-- Globals are read inside the handler so loading this file never
-- touches the client API before it exists, and so tests can run first.
local function onItemTooltip(tooltip, data)
    if not ns.db then
        return
    end
    if tooltip ~= _G.GameTooltip and tooltip ~= _G.ItemRefTooltip then
        return
    end
    if type(data) ~= "table" or type(data.id) ~= "number" then
        return
    end
    local lines = Tooltip.Lines(ns.db, data.id, classColorOf)
    if #lines == 0 then
        return
    end
    tooltip:AddLine(" ")
    for _, line in ipairs(lines) do
        tooltip:AddDoubleLine(line.left, line.right, line.r, line.g, line.b, 1, 1, 1)
    end
end

-- AddTooltipPostCall is Blizzard's public registration API, not a hook.
if _G.TooltipDataProcessor and _G.TooltipDataProcessor.AddTooltipPostCall
    and _G.Enum and _G.Enum.TooltipDataType then
    _G.TooltipDataProcessor.AddTooltipPostCall(_G.Enum.TooltipDataType.Item, onItemTooltip)
end
