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
Tabs.BODY_TOP = 224
Tabs.BODY_BOTTOM = 30

-- Extra pixels the open lure list pushes the tab strip and body down: the
-- picker list opens inside the header, so the tabs must follow it instead of
-- sliding under the list. SetOffset updates it, and the layout below adds it
-- to the base offsets.
Tabs.extra = 0

-- Pixels the key hint and plan stop rows push the tab strip and body down while they show.
Tabs.planExtra = 0

-- How many rows fit between the header band and the grip strip: whole rows
-- only, never negative. The band moves with Tabs.extra so an open picker
-- list shrinks the rows the same way it moves the body down. A frame height
-- that is not a number gives 0, so a half built window simply shows nothing
-- instead of breaking the draw.
function Tabs.Capacity(frameHeight)
    if type(frameHeight) ~= "number" then
        return 0
    end
    return math.max(0, math.floor((frameHeight - Tabs.BODY_TOP - Tabs.extra - Tabs.planExtra - Tabs.BODY_BOTTOM) / Tabs.ROW_HEIGHT))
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

-- Keep only the first `capacity` lines when the list is too long, dropping
-- from the end so the header and column head survive.
local function cut(lines, capacity)
    if #lines <= capacity then
        return lines
    end
    local out = {}
    for i = 1, capacity do
        out[#out + 1] = lines[i]
    end
    return out
end

-- The lines of the "This session" tab from a Body.SessionModel result, cut to
-- capacity. Each line is { kind, cols = { strings }, itemID = number or nil }.
-- Bad input never throws; anything that is not the right shape gives {}.
function Tabs.SessionLines(model, capacity)
    if type(model) ~= "table" or type(capacity) ~= "number" or capacity < 1 then
        return {}
    end

    local lines = {}

    -- A header line when model.header is a string.
    if type(model.header) == "string" then
        lines[#lines + 1] = { kind = "note", cols = { model.header } }
    end

    local state = model.state

    -- Not the rows state: just a note line (if present) and we're done.
    if state ~= "rows" then
        if type(model.note) == "string" then
            lines[#lines + 1] = { kind = "note", cols = { model.note } }
        end
        return cut(lines, capacity)
    end

    -- The rows state: header note + head + N rows + more + total + worthNote.
    local fixed = (type(model.header) == "string" and 1 or 0)
        + 1  -- head
        + 1  -- total
        + (type(model.worthNote) == "string" and 1 or 0)

    -- Head line.
    lines[#lines + 1] = { kind = "head", cols = { "Fish", "Caught", "Worth now" } }

    local shown, more = Tabs.Fit(model.rows, capacity - fixed, "fish")

    -- One row line per shown entry, skipping non-table entries.
    if type(shown) == "table" then
        for _, row in ipairs(shown) do
            if type(row) == "table" then
                lines[#lines + 1] = {
                    kind = "row",
                    cols = { row.name, tostring(row.count), row.worth },
                    itemID = row.itemID,
                }
            end
        end
    end

    -- The "+N more..." line when Tabs.Fit returned one.
    if more ~= nil then
        lines[#lines + 1] = { kind = "more", cols = { more } }
    end

    -- Total line, using count 0 and "" when total is missing.
    local total = model.total
    local totalCount = (type(total) == "table" and type(total.count) == "number")
        and total.count or 0
    local totalWorth = (type(total) == "table" and type(total.worth) == "string")
        and total.worth or ""
    lines[#lines + 1] = { kind = "total", cols = { "Total", tostring(totalCount), totalWorth } }

    -- Worth note line when it's a string.
    if type(model.worthNote) == "string" then
        lines[#lines + 1] = { kind = "note", cols = { model.worthNote } }
    end

    -- Keep the first lines, dropping from the end.
    return cut(lines, capacity)
end

-- The lines of the "Lifetime" tab from a Body.LifetimeModel result, cut to
-- capacity. Each line is { kind, cols = { strings }, itemID = number or nil }.
-- Bad input never throws; anything that is not the right shape gives {}.
-- The zone table keeps a reserve so a long fish list never starves it: its
-- room is min(zoneCount + 1, 4), the head plus up to three zone lines.
function Tabs.LifetimeLines(model, capacity)
    if type(model) ~= "table" or type(capacity) ~= "number" or capacity < 1 then
        return {}
    end

    local lines = {}

    -- A header line when model.header is a string.
    if type(model.header) == "string" then
        lines[#lines + 1] = { kind = "note", cols = { model.header } }
    end

    local state = model.state

    -- Not the rows state: just a note line (if present) and we're done.
    if state ~= "rows" then
        if type(model.note) == "string" then
            lines[#lines + 1] = { kind = "note", cols = { model.note } }
        end
        return cut(lines, capacity)
    end

    -- The rows state: note + head + N rows + more + total + worthNote, then
    -- the zone block in whatever is left.
    -- One row line per shown entry, skipping non-table entries.
    if type(model.note) == "string" then
        lines[#lines + 1] = { kind = "note", cols = { model.note } }
    end

    local zones = type(model.zones) == "table" and model.zones or {}
    local zoneCount = #zones
    local notesSoFar = #lines
    local fishFixed = notesSoFar + 1  -- head
        + 1  -- total
        + (type(model.worthNote) == "string" and 1 or 0)
    local zoneReserve = zoneCount == 0 and 0 or math.min(zoneCount + 1, 4)

    lines[#lines + 1] = { kind = "head", cols = { "Fish", "Caught", "Worth now", "Last" } }

    local shown, more = Tabs.Fit(model.rows, capacity - fishFixed - zoneReserve, "fish")
    if type(shown) == "table" then
        for _, row in ipairs(shown) do
            if type(row) == "table" then
                lines[#lines + 1] = {
                    kind = "row",
                    cols = { row.name, tostring(row.count), row.worth, row.last },
                    itemID = row.itemID,
                }
            end
        end
    end

    -- The "+N more..." line when Tabs.Fit returned one.
    if more ~= nil then
        lines[#lines + 1] = { kind = "more", cols = { more } }
    end

    -- Total line, using count 0 and "" when total is missing.
    local total = model.total
    local totalCount = (type(total) == "table" and type(total.count) == "number")
        and total.count or 0
    local totalWorth = (type(total) == "table" and type(total.worth) == "string")
        and total.worth or ""
    lines[#lines + 1] = { kind = "total", cols = { "Total", tostring(totalCount), totalWorth, "" } }

    -- Worth note line when it's a string.
    if type(model.worthNote) == "string" then
        lines[#lines + 1] = { kind = "note", cols = { model.worthNote } }
    end

    -- The zone block only draws with two free lines at least: one for its own
    -- head and one for a zone line. With less room nothing is added.
    if zoneCount > 0 then
        local left = capacity - #lines
        if left >= 2 then
            lines[#lines + 1] = { kind = "zonehead", cols = { "Zone", "Fish", "Sessions" } }
            local zshown, zmore = Tabs.Fit(zones, left - 1, "zones")
            if type(zshown) == "table" then
                for _, zone in ipairs(zshown) do
                    if type(zone) == "table" then
                        lines[#lines + 1] = {
                            kind = "zone",
                            cols = { zone.zone, tostring(zone.fish), zone.sessions },
                        }
                    end
                end
            end
            if zmore ~= nil then
                lines[#lines + 1] = { kind = "more", cols = { zmore } }
            end
        end
    end

    -- Keep the first lines, dropping from the end.
    return cut(lines, capacity)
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

-- The offset of the tab row below the window top. It sits right under the
-- lure row; the key hint and plan stop rows push it down through planExtra.
Tabs.TAB_TOP = 182

-- Re-anchor the first tab at the current offsets; the second tab hangs from
-- the first, so it follows. A no-op until BuildTabs has built a first tab.
local function anchorFirstTab()
    local first = Tabs.tabs[Tabs.NAMES[1]]
    if first ~= nil then
        first:ClearAllPoints()
        first:SetPoint("TOPLEFT", Tabs.parent, "TOPLEFT", 12, -(Tabs.TAB_TOP + Tabs.extra + Tabs.planExtra))
    end
end

-- The offset of the open lure list pushes the tabs down. The list opens in
-- the header, so the tab strip and body must follow it to stay visible.
function Tabs.SetOffset(px)
    if type(px) ~= "number" then
        return
    end
    Tabs.extra = math.max(0, px)
    anchorFirstTab()
end

-- The pixels the key hint and plan stop rows push the tabs and body down while they show.
-- Bar.PlacePlan feeds it their combined height, or zero when neither shows.
function Tabs.SetPlanOffset(px)
    if type(px) ~= "number" then
        return
    end
    Tabs.planExtra = math.max(0, px)
    anchorFirstTab()
end

-- State fields for the two tabs: which one is selected and the built buttons.
Tabs.selected = "This session"
Tabs.tabs = {}

-- Returns the currently selected tab name.
function Tabs.Selected()
    return Tabs.selected
end

-- Selects a tab by name. Ignores a name not in Tabs.NAMES (returns false).
-- Sets Tabs.selected = name; calls tab:SetSelected(label == name) on each
-- built tab; then calls Tabs.Refresh() when it is a function. Returns true.
function Tabs.SelectTab(name)
    -- Ignore a name not in Tabs.NAMES.
    local validName = false
    for _, n in ipairs(Tabs.NAMES) do
        if n == name then
            validName = true
            break
        end
    end
    if not validName then
        return false
    end

    Tabs.selected = name

    -- SetSelected on each built tab, only when that method exists.
    for _, tab in pairs(Tabs.tabs) do
        if type(tab.SetSelected) == "function" then
            tab:SetSelected(tab.tabText == name)
        end
    end

    -- Refresh when it's a function.
    if type(Tabs.Refresh) == "function" then
        Tabs.Refresh()
    end

    return true
end

-- Builds the tab buttons into parent. Idempotent: returns early when Tabs.tabs
-- already has entries. Needs _G.CreateFrame to be a function or nothing happens.
-- For each label in Tabs.NAMES, creates a Button with MinimalTabTemplate, sets
-- its text, sizes it, anchors it, and wires OnClick to Tabs.SelectTab(label).
-- Finally calls Tabs.SelectTab(Tabs.selected) so the selected look is applied.
function Tabs.BuildTabs(parent)
    Tabs.parent = parent
    if next(Tabs.tabs) ~= nil then
        return
    end

    if type(_G.CreateFrame) ~= "function" then
        return
    end

    local previousTab = nil
    for i, label in ipairs(Tabs.NAMES) do
        local tab = _G.CreateFrame("Button", "MehloFishingTab" .. i, parent, "MinimalTabTemplate")
        tab.tabText = label

        -- Call OnLoad only when it's a function.
        if type(tab.OnLoad) == "function" then
            tab:OnLoad()
        end

        -- When tab.Text is a table with SetText, set the label.
        if type(tab.Text) == "table" and type(tab.Text.SetText) == "function" then
            tab.Text:SetText(label)
        end

        -- Width from GetStringWidth (a number), plus padding; else default 110.
        local width = 110
        if type(tab.Text) == "table" and type(tab.Text.GetStringWidth) == "function" then
            local w = tab.Text:GetStringWidth()
            if type(w) == "number" then
                width = w + 40
            end
        end

        tab:SetSize(width, 37)

        -- Anchor: first tab at TOPLEFT of parent, others LEFT of previous.
        if i == 1 then
            tab:SetPoint("TOPLEFT", parent, "TOPLEFT", 12, -(Tabs.TAB_TOP + Tabs.extra + Tabs.planExtra))
        else
            tab:SetPoint("LEFT", previousTab, "RIGHT", 5, 0)
        end

        -- Wire OnClick to select this tab.
        tab:SetScript("OnClick", function()
            Tabs.SelectTab(label)
        end)

        Tabs.tabs[label] = tab
        previousTab = tab
    end

    -- Apply the selected look once so the current selection shows.
    Tabs.SelectTab(Tabs.selected)
end

-- Pooled line frames for the tab body. Tabs.parent is the window the tab
-- buttons and line frames live in, set by BuildTabs. Tabs.pool caches the
-- line frames by index so a redraw reuses them instead of rebuilding.
Tabs.parent = nil
Tabs.pool = {}

-- The pooled line frame i, created on first use. Returns nil without a parent
-- or CreateFrame. Each line is a Button Tabs.ROW_HEIGHT tall with a list
-- line.cells of 4 FontStrings and an itemID field its OnEnter tooltip uses.
function Tabs.Line(i)
    if Tabs.parent == nil or type(_G.CreateFrame) ~= "function" then
        return nil
    end

    local line = Tabs.pool[i]
    if line ~= nil then
        return line
    end

    line = _G.CreateFrame("Button", nil, Tabs.parent)
    line:SetHeight(Tabs.ROW_HEIGHT)

    line.cells = {}
    for c = 1, 4 do
        local cell = line:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        cell:SetWordWrap(false)
        line.cells[#line.cells + 1] = cell
    end

    line:SetScript("OnEnter", function()
        if type(line.itemID) == "number" and type(_G.GameTooltip) == "table" then
            _G.GameTooltip:SetOwner(line, "ANCHOR_RIGHT")
            if type(_G.GameTooltip.SetItemByID) == "function" then
                _G.GameTooltip:SetItemByID(line.itemID)
            else
                _G.GameTooltip:SetHyperlink("item:" .. line.itemID)
            end
            _G.GameTooltip:Show()
        end
    end)

    line:SetScript("OnLeave", function()
        if type(_G.GameTooltip) == "table" then
            _G.GameTooltip:Hide()
        end
    end)

    Tabs.pool[i] = line
    return line
end

-- Draw the lines into the pooled frames, one line frame per line. The kind
-- argument ("session" or "lifetime") picks the column set for the head, row
-- and total lines only; every record draws its columns and color from its own
-- rec.kind. A non-table lines counts as empty, a non-number width uses 360.
-- Returns the number of lines drawn.
function Tabs.Draw(lines, width, kind)
    if type(lines) ~= "table" then
        lines = {}
    end
    if type(width) ~= "number" then
        width = 360
    end

    for i, rec in ipairs(lines) do
        local frame = Tabs.Line(i)
        if frame ~= nil then
            frame.itemID = rec.itemID
            frame:ClearAllPoints()
            frame:SetPoint("TOPLEFT", Tabs.parent, "TOPLEFT", 0, -(Tabs.BODY_TOP + Tabs.extra + Tabs.planExtra + (i - 1) * Tabs.ROW_HEIGHT))
            frame:SetWidth(width)
            frame:Show()

            local columns
            if rec.kind == "note" or rec.kind == "more" then
                columns = { { x = 16, w = math.max(40, width - 32), justify = "LEFT" } }
            elseif rec.kind == "zonehead" or rec.kind == "zone" then
                columns = Tabs.Columns(width, "zones")
            else
                columns = Tabs.Columns(width, kind)
            end

            local r, g, b
            if rec.kind == "note" or rec.kind == "more" then
                r, g, b = 0.6, 0.6, 0.6
            elseif rec.kind == "head" or rec.kind == "zonehead" or rec.kind == "total" then
                r, g, b = 1, 0.82, 0
            else
                r, g, b = 1, 1, 1
            end

            local cols = type(rec.cols) == "table" and rec.cols or {}
            for j, col in ipairs(columns) do
                local cell = frame.cells[j]
                if cell ~= nil then
                    cell:ClearAllPoints()
                    cell:SetPoint("TOPLEFT", frame, "TOPLEFT", col.x, 0)
                    cell:SetWidth(col.w)
                    cell:SetJustifyH(col.justify)
                    cell:SetText(cols[j] or "")
                    cell:SetTextColor(r, g, b)
                    cell:Show()
                end
            end
            for j = #columns + 1, #frame.cells do
                local cell = frame.cells[j]
                if cell ~= nil then
                    cell:SetText("")
                end
            end
        end
    end

    for i = #lines + 1, #Tabs.pool do
        local frame = Tabs.pool[i]
        if frame ~= nil then
            frame:Hide()
        end
    end

    return #lines
end

-- The live inputs the two Body models need, gathered into one table. Every
-- field is guarded so a missing client API never throws.
function Tabs.Context()
    local ctx = {}

    -- time may be absent on a stripped client.
    if type(_G.time) == "function" then
        local t = _G.time()
        if type(t) == "number" then
            ctx.now = t
        end
    end

    -- UnitGUID may be absent; only a string result is useful.
    if type(_G.UnitGUID) == "function" then
        local g = _G.UnitGUID("player")
        if type(g) == "string" then
            ctx.guid = g
        end
    end

    -- DisplayName needs a valid db and guid; pcall guards a missing Data table.
    do
        local ok, result
        if type(ctx.guid) == "string" and type(ns.db) == "table" then
            local record = ns.db.characters and ns.db.characters[ctx.guid] or nil
            ok, result = pcall(ns.Data.DisplayName, record)
        else
            ok, result = pcall(function() return ns.Data.DisplayName(nil) end)
        end
        if ok and type(result) == "string" then
            ctx.name = result
        end
    end

    -- Core may be absent or CurrentZone missing.
    if ns.Core ~= nil and type(ns.Core.CurrentZone) == "function" then
        local ok, z = pcall(ns.Core.CurrentZone)
        if ok and type(z) == "string" then
            ctx.zone = z
        end
    end

    -- Keys view may be absent; poleWorn is true only when the view says so.
    if ns.Keys ~= nil and type(ns.Keys.GetView) == "function" then
        local view = ns.Keys.GetView()
        if type(view) == "table" and view.poleWorn == true then
            ctx.poleWorn = true
        end
    end

    -- installed must be a number to be meaningful.
    if type(ns.db) == "table" and type(ns.db.installed) == "number" then
        ctx.installed = ns.db.installed
    end

    -- Item names from the market cache or the old tooltip; neither exists on
    -- a stripped client, so the function returns nil. When GetItemNameByID
    -- has no name yet, ask the client to load the item (this request is what
    -- makes GET_ITEM_INFO_RECEIVED fire for this item) and pass back its
    -- first return value.
    if _G.C_Item ~= nil and type(_G.C_Item.GetItemNameByID) == "function" then
        ctx.nameOf = function(itemID)
            local name = _G.C_Item.GetItemNameByID(itemID)
            if name ~= nil then
                return name
            end
            local ask = (type(_G.C_Item.GetItemInfo) == "function" and _G.C_Item.GetItemInfo) or _G.GetItemInfo
            if type(ask) == "function" then
                return (ask(itemID))
            end
            return nil
        end
    elseif type(_G.GetItemInfo) == "function" then
        ctx.nameOf = function(itemID)
            return _G.GetItemInfo(itemID)
        end
    else
        ctx.nameOf = function() return nil end
    end

    -- Market price lookup when the addon is loaded.
    if type(_G.MehloMarket_BuyPriceFor) == "function" then
        ctx.priceFn = function(itemID)
            return _G.MehloMarket_BuyPriceFor(itemID)
        end
    end

    return ctx
end

-- Paint the selected tab from live data. A failed lookup falls back to an
-- empty state rather than breaking the window.
function Tabs.Refresh()
    if Tabs.parent == nil or type(ns.db) ~= "table" then
        return 0
    end
    local ctx = Tabs.Context()
    local width = type(Tabs.parent.GetWidth) == "function" and Tabs.parent:GetWidth() or 360
    local height = type(Tabs.parent.GetHeight) == "function" and Tabs.parent:GetHeight() or 460
    local capacity = Tabs.Capacity(height)
    local lines, kind
    if Tabs.selected == "Lifetime" then
        kind = "lifetime"
        local life = nil
        if type(ctx.guid) == "string" then
            local ok, result = pcall(ns.Catches.Lifetime, ns.db, ctx.guid, ctx.priceFn)
            if ok then life = result end
        end
        lines = Tabs.LifetimeLines(ns.Body.LifetimeModel(life, ctx), capacity)
    else
        kind = "session"
        local snap = nil
        if ctx.zone ~= nil and ctx.now ~= nil then
            local ok, result = pcall(ns.Session.Snapshot, ctx.zone, ctx.now)
            if ok then snap = result end
        end
        lines = Tabs.SessionLines(ns.Body.SessionModel(snap, ctx), capacity)
    end
    return Tabs.Draw(lines, width, kind)
end

ns.Tabs = Tabs