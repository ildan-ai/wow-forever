local _, ns = ...

local Tabs = {}

-- The pure layout of the two tabs and their column headers: no frames, just
-- the numbers a drawer needs. Every function here tolerates bad input by
-- answering a safe default instead of throwing, because the window is laid
-- out from snapshots that may be partial or odd sizes.

-- The tab names in the order the toggle draws them, plus the pixels the body
-- works inside: one row at the top of the body area and the strip the body
-- keeps clear of the window bottom for the grip.
Tabs.NAMES = { "This session", "Lifetime" }
Tabs.ROW_HEIGHT = 16
Tabs.BODY_TOP = 206
Tabs.BODY_BOTTOM = 30

-- How many rows fit between the header band and the grip strip: whole rows
-- only, never negative. A frame height that is not a number gives 0, so a
-- half built window simply shows nothing instead of breaking the draw.
function Tabs.Capacity(frameHeight)
    if type(frameHeight) ~= "number" then
        return 0
    end
    return math.max(0, math.floor((frameHeight - Tabs.BODY_TOP - Tabs.BODY_BOTTOM) / Tabs.ROW_HEIGHT))
end

-- Truncate a list to what fits in room lines: hand back the same table when
-- it fits, or the first room - 1 entries plus a "+N more noun." note that
-- claims the one line kept free for it. A non-table counts as empty and a
-- room that is not a number counts as 0, so partial snapshots still lay out.
function Tabs.Fit(items, room, noun)
    if type(items) ~= "table" then
        items = {}
    end
    if type(room) ~= "number" then
        room = 0
    end
    if #items <= room then
        return items, nil
    end
    local shown = math.max(0, room - 1)
    local out = {}
    for i = 1, shown do
        out[i] = items[i]
    end
    return out, "+" .. (#items - shown) .. " more " .. tostring(noun) .. ". Make the window taller."
end

-- The margin every column stays inside on each side of the window.
local MARGIN = 16

-- The fixed widths per kind, listed left to right as they read in a row.
-- Placement below walks them right to left against the right margin; the
-- name column takes whatever is left, never below the floor width, so long
-- names still read.
local KINDS = {
    session = { { w = 60, key = "caught" }, { w = 90, key = "worth" } },
    lifetime = { { w = 50, key = "caught" }, { w = 80, key = "worth" }, { w = 70, key = "last" } },
    zones = { { w = 60, key = "fish" }, { w = 90, key = "sessions" } },
}

local NAME_FLOOR = 40

-- One column record: its left offset from the window left edge, its width,
-- and which way its text sits against the cell.
local function column(x, w, justify)
    return { x = x, w = w, justify = justify }
end

-- The columns of one tab kind, laid inside the width between the margins.
-- The result lists columns left to right: the LEFT justified name first,
-- then every other column RIGHT justified. A width that is not a number
-- uses 360; an unknown kind falls back to the session columns, so a caller
-- with stale data still gets a sensible line up.
function Tabs.Columns(width, kind)
    local w = type(width) == "number" and width or 360
    local spec = KINDS[kind] or KINDS.session
    -- Place the fixed columns right to left against the right margin first,
    -- collecting them back to front.
    local placed = {}
    local rightEdge = w - MARGIN
    for i = #spec, 1, -1 do
        local entry = spec[i]
        rightEdge = rightEdge - entry.w
        table.insert(placed, 1, { entry = entry, x = rightEdge, w = entry.w })
    end
    -- The name column spans from the margin to the first fixed column's edge, never below its floor.
    local nameW = placed[1].x - MARGIN
    if nameW < NAME_FLOOR then
        nameW = NAME_FLOOR
    end
    -- Hand back plain records in reading order, the LEFT justified name
    -- first and every other column RIGHT justified.
    local out = { column(MARGIN, nameW, "LEFT") }
    for _, p in ipairs(placed) do
        out[#out + 1] = column(p.x, p.w, "RIGHT")
    end
    return out
end

ns.Tabs = Tabs