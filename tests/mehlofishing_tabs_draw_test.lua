-- Tests for Tabs.Line pooling and tooltips in MehloFishing/Tabs.lua.
-- Uses a fake CreateFrame whose frames record SetScript handlers and have
-- CreateFontString returning fake strings, same loading pattern as
-- mehlofishing_tabs_frame_test.lua. Fake frames answer a no-op function for
-- any missing key, so fields are read with rawget.

local function freshTabs()
    local ns = {}
    local chunk = loadfile("MehloFishing/Tabs.lua")
    assert(chunk, "cannot load MehloFishing/Tabs.lua")
    chunk("MehloFishing", ns)
    assert(type(ns.Tabs) == "table", "Tabs.lua did not define ns.Tabs")
    return ns
end

-- A fake frame recording scripts and font strings created through CreateFontString.
local function newFakeFrame(kind, name, parent)
    local f = {
        kind = kind,
        name = name,
        parent = parent,
        scripts = {},
        height = nil,
        width = nil,
        cells = {},
        strings = {},
        itemID = nil,
        points = {},
        shown = nil,
    }

    function f:SetHeight(h)
        self.height = h
    end

    function f:SetWidth(w)
        self.width = w
    end

    function f:SetPoint(point, relativeTo, relativePoint, x, y)
        self.points[#self.points + 1] = {
            point = point,
            relativeTo = relativeTo,
            relativePoint = relativePoint,
            x = x,
            y = y,
        }
    end

    function f:SetScript(scriptName, handler)
        self.scripts[scriptName] = handler
    end

    function f:Show()
        self.shown = true
    end

    function f:Hide()
        self.shown = false
    end

    function f:ClearAllPoints()
        self.points = {}
    end

    function f:CreateFontString(justify, layer, template)
        local cell = {
            justify = justify,
            layer = layer,
            template = template,
            wordWrap = nil,
            width = nil,
            text = nil,
            color = nil,
            points = {},
            shown = nil,
        }
        function cell:SetWordWrap(enabled)
            self.wordWrap = enabled
        end
        function cell:SetWidth(w)
            self.width = w
        end
        function cell:SetJustifyH(justify)
            self.justify = justify
        end
        function cell:SetText(text)
            self.text = text
        end
        function cell:SetTextColor(r, g, b)
            self.color = { r, g, b }
        end
        function cell:SetPoint(point, relativeTo, relativePoint, x, y)
            self.points[#self.points + 1] = {
                point = point,
                relativeTo = relativeTo,
                relativePoint = relativePoint,
                x = x,
                y = y,
            }
        end
        function cell:ClearAllPoints()
            self.points = {}
        end
        function cell:Show()
            self.shown = true
        end
        function cell:Hide()
            self.shown = false
        end
        self.strings[#self.strings + 1] = cell
        return cell
    end

    setmetatable(f, {
        __index = function(_, key)
            -- Any missing method returns a no-op.
            return function() end
        end,
    })

    return f
end

local function fakeCreateFrameRecorder()
    local frames = {}
    _G.CreateFrame = function(kind, name, parent)
        local f = newFakeFrame(kind, name, parent)
        frames[#frames + 1] = f
        return f
    end
    return frames
end

local function fakeTooltip(recorder)
    return {
        SetOwner = function(_, owner, anchor)
            recorder[#recorder + 1] = { call = "SetOwner", owner = owner, anchor = anchor }
        end,
        SetItemByID = function(_, id)
            recorder[#recorder + 1] = { call = "SetItemByID", id = id }
        end,
        SetHyperlink = function(_, link)
            recorder[#recorder + 1] = { call = "SetHyperlink", link = link }
        end,
        Show = function()
            recorder[#recorder + 1] = { call = "Show" }
        end,
        Hide = function()
            recorder[#recorder + 1] = { call = "Hide" }
        end,
    }
end

-- A fake world with a parent frame and CreateFrame installed, tabs built.
local function buildWithTabs()
    local fresh = freshTabs()
    local fakeParent = { kind = "Window", name = "TestWindow" }
    local frames = fakeCreateFrameRecorder()
    fresh.Tabs.BuildTabs(fakeParent)
    return fresh, fakeParent, frames
end

return {
    -- Line(1) twice returns the same pooled frame.
    draw_line_pool_reuses_frame = function(_, assert_eq)
        local fresh, fakeParent = buildWithTabs()

        local first = fresh.Tabs.Line(1)
        local second = fresh.Tabs.Line(1)

        assert(first ~= nil, "Line(1) returned nil")
        assert_eq(first, second)
        assert_eq(rawget(first, "parent"), fakeParent)
    end,

    -- Line without BuildTabs (no parent) returns nil.
    draw_line_without_parent_returns_nil = function(_, assert_eq)
        local fresh = freshTabs()
        fakeCreateFrameRecorder()

        local line = fresh.Tabs.Line(1)
        assert_eq(line, nil)
    end,

    -- A created frame has 4 cells and the right height.
    draw_line_has_four_cells = function(_, assert_eq)
        local fresh = buildWithTabs()

        local line = fresh.Tabs.Line(1)
        assert_eq(#line.cells, 4)
        assert_eq(rawget(line, "height"), fresh.Tabs.ROW_HEIGHT)
        for i, cell in ipairs(line.cells) do
            assert_eq(rawget(cell, "wordWrap"), false)
            assert_eq(rawget(cell, "template"), "GameFontHighlightSmall")
            assert_eq(rawget(cell, "layer"), "OVERLAY")
        end
    end,

    -- OnEnter on a frame with itemID calls SetOwner, SetItemByID, Show.
    draw_line_on_enter_shows_tooltip = function(_, assert_eq)
        local fresh = buildWithTabs()
        local line = fresh.Tabs.Line(1)
        line.itemID = 6291

        local recorder = {}
        _G.GameTooltip = fakeTooltip(recorder)

        line.scripts["OnEnter"](line)

        assert_eq(#recorder, 3)
        assert_eq(recorder[1].call, "SetOwner")
        assert_eq(recorder[1].anchor, "ANCHOR_RIGHT")
        assert_eq(rawget(recorder[1], "owner"), line)
        assert_eq(recorder[2].call, "SetItemByID")
        assert_eq(recorder[2].id, 6291)
        assert_eq(recorder[3].call, "Show")
    end,

    -- OnLeave hides the tooltip.
    draw_line_on_leave_hides_tooltip = function(_, assert_eq)
        local fresh = buildWithTabs()
        local line = fresh.Tabs.Line(1)

        local recorder = {}
        _G.GameTooltip = fakeTooltip(recorder)

        line.scripts["OnLeave"](line)

        assert_eq(#recorder, 1)
        assert_eq(recorder[1].call, "Hide")
    end,

    -- No itemID means OnEnter shows nothing.
    draw_line_on_enter_without_itemid_shows_nothing = function(_, assert_eq)
        local fresh = buildWithTabs()
        local line = fresh.Tabs.Line(1)

        local recorder = {}
        _G.GameTooltip = fakeTooltip(recorder)

        line.scripts["OnEnter"](line)

        assert_eq(#recorder, 0)
    end,

    -- A GameTooltip lacking SetItemByID uses SetHyperlink("item:6291").
    draw_line_on_enter_falls_back_to_set_hyperlink = function(_, assert_eq)
        local fresh = buildWithTabs()
        local line = fresh.Tabs.Line(1)
        line.itemID = 6291

        local recorder = {}
        local tooltip = fakeTooltip(recorder)
        tooltip.SetItemByID = nil
        _G.GameTooltip = tooltip

        line.scripts["OnEnter"](line)

        assert_eq(#recorder, 3)
        assert_eq(recorder[1].call, "SetOwner")
        assert_eq(recorder[2].call, "SetHyperlink")
        assert_eq(recorder[2].link, "item:6291")
        assert_eq(recorder[3].call, "Show")
    end,

    -- Draw places rows down the body: lines at width 360 kind "session" return
    -- 3; frame 3's first point y equals -(250 + 2*16); frames shown.
    draw_places_rows_down_the_body = function(_, assert_eq)
        local fresh, fakeParent, frames = buildWithTabs()

        local lines = {
            { kind = "note", cols = { "Some note" } },
            { kind = "head", cols = { "Fish", "Caught", "Worth now" } },
            { kind = "row", cols = { "Fish", "1", "5s" }, itemID = 6291 },
        }

        local drawn = fresh.Tabs.Draw(lines, 360, "session")

        assert_eq(drawn, 3)
        -- Three line frames created (frames[3..5] after the two tab buttons).
        assert_eq(#frames, 5)
        local frame3 = frames[5]
        assert_eq(frame3.points[1].y, -(250 + 2 * 16))
        assert_eq(rawget(frame3, "shown"), true)
    end,

    -- Draw shifts every line down when the open list pushes the body: line 1
    -- sits at -(250 + extra) instead of -250.
    draw_line_one_at_body_top_plus_extra = function(_, assert_eq)
        local fresh, fakeParent, frames = buildWithTabs()

        fresh.Tabs.extra = 44

        local lines = {
            { kind = "note", cols = { "Some note" } },
            { kind = "row", cols = { "Fish", "1", "5s" } },
        }

        local drawn = fresh.Tabs.Draw(lines, 360, "session")

        assert_eq(drawn, 2)
        assert_eq(frames[3].points[1].y, -(250 + 44))
        assert_eq(frames[4].points[1].y, -(250 + 44 + 16))

        fresh.Tabs.extra = 0
    end,

    -- Draw head and note colors and text: head cell 1 text "Fish" color
    -- {1,0.82,0}; note cell 1 color {0.6,0.6,0.6}, width 328, first point x 16.
    draw_head_and_note_colors_and_text = function(_, assert_eq)
        local fresh, fakeParent, frames = buildWithTabs()

        local lines = {
            { kind = "note", cols = { "My note" } },
            { kind = "head", cols = { "Fish", "Caught", "Worth now" } },
        }

        fresh.Tabs.Draw(lines, 360, "session")

        local noteFrame = frames[3]
        local noteCell = noteFrame.cells[1]
        assert_eq(noteCell.text, "My note")
        -- Note color is gray.
        local noteColor = rawget(noteCell, "color")
        assert_eq(noteColor[1], 0.6)
        assert_eq(noteColor[2], 0.6)
        assert_eq(noteColor[3], 0.6)
        -- Note width and first point x: width = max(40, 360-32) = 328, x = 16.
        assert_eq(rawget(noteCell, "width"), 328)
        assert_eq(noteCell.points[1].x, 16)

        local headFrame = frames[4]
        local headCell = headFrame.cells[1]
        assert_eq(headCell.text, "Fish")
        local hc = rawget(headCell, "color")
        assert_eq(hc[1], 1)
        assert_eq(hc[2], 0.82)
        assert_eq(hc[3], 0)
    end,

    -- Draw row columns: the row's 3rd cell justify "RIGHT" and 1st "LEFT"
    -- with the row's itemID stored on the frame.
    draw_row_columns_right_justified = function(_, assert_eq)
        local fresh, fakeParent, frames = buildWithTabs()

        local lines = {
            { kind = "row", cols = { "River", "3", "12s" }, itemID = 6291 },
        }

        fresh.Tabs.Draw(lines, 360, "session")

        local frame = frames[3]
        local cell1 = frame.cells[1]
        local cell3 = frame.cells[3]
        assert_eq(cell1.text, "River")
        assert_eq(cell3.text, "12s")
        assert_eq(rawget(cell1, "justify"), "LEFT")
        assert_eq(rawget(cell3, "justify"), "RIGHT")
        assert_eq(frame.itemID, 6291)
    end,

    -- Draw hides unused frames: Draw 3 lines then 1 line: frames 2 and 3 hidden.
    draw_hides_unused_frames = function(_, assert_eq)
        local fresh, fakeParent, frames = buildWithTabs()

        local lines3 = {
            { kind = "note", cols = { "a" } },
            { kind = "note", cols = { "b" } },
            { kind = "note", cols = { "c" } },
        }
        fresh.Tabs.Draw(lines3, 360, "session")

        local lines1 = {
            { kind = "note", cols = { "only" } },
        }
        fresh.Tabs.Draw(lines1, 360, "session")

        -- frame 1 (index 3 in frames, 0-based from tab buttons) is shown
        -- frames 2 and 3 (the pooled line frames for i=2,3) are hidden
        local lineFrame1 = frames[3]
        local lineFrame2 = frames[4]
        local lineFrame3 = frames[5]
        assert_eq(rawget(lineFrame1, "shown"), true)
        assert_eq(rawget(lineFrame2, "shown"), false)
        assert_eq(rawget(lineFrame3, "shown"), false)
    end,

    -- Draw zone record uses zone columns: a "zone" record with cols
    -- {"Barrens","4","2"} in kind "lifetime": 3 cells with text, 4th cell text "".
    draw_zone_record_uses_zone_columns = function(_, assert_eq)
        local fresh, fakeParent, frames = buildWithTabs()

        local lines = {
            { kind = "zone", cols = { "Barrens", "4", "2" } },
        }

        fresh.Tabs.Draw(lines, 360, "lifetime")

        local frame = frames[3]
        assert_eq(frame.cells[1].text, "Barrens")
        assert_eq(frame.cells[2].text, "4")
        assert_eq(frame.cells[3].text, "2")
        assert_eq(frame.cells[4].text, "")
    end,

    -- Session tab with no session draws "No session yet..." note line.
    refresh_session_tab_no_session_draws_note = function(_, assert_eq)
        local saved = {}
        local function put(name, value)
            if saved[name] == nil then saved[name] = { has = _G[name] ~= nil, old = _G[name] } end
            _G[name] = value
        end
        local function restore()
            for name, record in pairs(saved) do
                if record.has then _G[name] = record.old else _G[name] = nil end
            end
            saved = {}
        end

        put("time", function() return 1000 end)
        put("UnitGUID", function() return "guid-123" end)

        local ns = {}
        loadfile("MehloFishing/Data.lua")("MehloFishing", ns)
        loadfile("MehloFishing/Catches.lua")("MehloFishing", ns)
        loadfile("MehloFishing/Session.lua")("MehloFishing", ns)
        loadfile("MehloFishing/Body.lua")("MehloFishing", ns)
        loadfile("MehloFishing/Tabs.lua")("MehloFishing", ns)

        ns.Core = { CurrentZone = function() return "Barrens" end }
        ns.db = { characters = {}, catches = {} }

        local frames = fakeCreateFrameRecorder()
        local fakeParent = { kind = "Window", name = "TestWindow" }
        fakeParent.GetWidth = function() return 360 end
        fakeParent.GetHeight = function() return 460 end
        ns.Tabs.BuildTabs(fakeParent)

        local drawn = ns.Tabs.Refresh()
        assert(drawn > 0, "Refresh should draw lines")

        local firstFrame = frames[3]
        local noteCell = firstFrame.cells[1]
        assert(noteCell.text:find("No session yet", 1, true) == 1,
            "first cell should start with 'No session yet', got: " .. tostring(noteCell.text))

        restore()
    end,

    -- After Session.Add, session tab draws head line and row with itemID.
    refresh_session_tab_with_catch_draws_head_and_row = function(_, assert_eq)
        local saved = {}
        local function put(name, value)
            if saved[name] == nil then saved[name] = { has = _G[name] ~= nil, old = _G[name] } end
            _G[name] = value
        end
        local function restore()
            for name, record in pairs(saved) do
                if record.has then _G[name] = record.old else _G[name] = nil end
            end
            saved = {}
        end

        put("time", function() return 1100 end)
        put("UnitGUID", function() return "guid-123" end)

        local ns = {}
        loadfile("MehloFishing/Data.lua")("MehloFishing", ns)
        loadfile("MehloFishing/Catches.lua")("MehloFishing", ns)
        loadfile("MehloFishing/Session.lua")("MehloFishing", ns)
        loadfile("MehloFishing/Body.lua")("MehloFishing", ns)
        loadfile("MehloFishing/Tabs.lua")("MehloFishing", ns)

        ns.Core = { CurrentZone = function() return "Barrens" end }
        ns.db = { characters = {}, catches = {} }

        local frames = fakeCreateFrameRecorder()
        local fakeParent = { kind = "Window", name = "TestWindow" }
        fakeParent.GetWidth = function() return 360 end
        fakeParent.GetHeight = function() return 460 end
        ns.Tabs.BuildTabs(fakeParent)

        ns.Session.Add("Barrens", 6291, 2, 1000)

        local ok, err = pcall(function()
            local drawn = ns.Tabs.Refresh()
            assert(drawn >= 2, "Refresh should draw at least head and one row")

            local headFound = false
            local rowFound = false
            local rowShown = false

            for _, frame in ipairs(frames) do
                if rawget(frame, "cells") then
                    if frame.cells[1] and frame.cells[1].text == "Fish" then
                        headFound = true
                    end
                end
                if rawget(frame, "itemID") == 6291 then
                    rowFound = true
                    if rawget(frame, "shown") then
                        rowShown = true
                    end
                end
            end

            assert(headFound, "No frame found with 'Fish' as first cell text")
            assert(rowFound, "No frame found with itemID 6291")
            assert(rowShown, "Frame with itemID 6291 is not shown")
        end)

        restore()
        if not ok then error(err, 0) end
    end,

    -- Lifetime tab with no saved catches draws counted-since header and note;
    -- with no parent returns 0.
    refresh_lifetime_tab_no_catches_draws_note_and_no_parent_returns_zero = function(_, assert_eq)
        local saved = {}
        local function put(name, value)
            if saved[name] == nil then saved[name] = { has = _G[name] ~= nil, old = _G[name] } end
            _G[name] = value
        end
        local function restore()
            for name, record in pairs(saved) do
                if record.has then _G[name] = record.old else _G[name] = nil end
            end
            saved = {}
        end

        put("time", function() return 1000 end)
        put("UnitGUID", function() return "guid-123" end)
        put("date", function(fmt, ts)
            if fmt == "%Y-%m-%d" then return "2026-12-21" end
            if fmt == "%b %d" then return "Dec 21" end
            return "unknown"
        end)

        local ns = {}
        loadfile("MehloFishing/Data.lua")("MehloFishing", ns)
        loadfile("MehloFishing/Catches.lua")("MehloFishing", ns)
        loadfile("MehloFishing/Session.lua")("MehloFishing", ns)
        loadfile("MehloFishing/Body.lua")("MehloFishing", ns)
        loadfile("MehloFishing/Tabs.lua")("MehloFishing", ns)

        ns.Core = { CurrentZone = function() return "Barrens" end }
        ns.db = { characters = {}, catches = {} }

        local frames = fakeCreateFrameRecorder()
        local fakeParent = { kind = "Window", name = "TestWindow" }
        fakeParent.GetWidth = function() return 360 end
        fakeParent.GetHeight = function() return 460 end
        ns.Tabs.BuildTabs(fakeParent)

        ns.Tabs.SelectTab("Lifetime")

        local drawn = ns.Tabs.Refresh()
        assert(drawn > 0, "Refresh should draw lines")

        local firstFrame = frames[3]
        local headerCell = firstFrame.cells[1]
        assert(headerCell.text:find("counted since Mehlo Fishing was installed", 1, true) ~= nil,
            "first line should contain 'counted since Mehlo Fishing was installed', got: " .. tostring(headerCell.text))

        local secondFrame = frames[4]
        local noteCell = secondFrame.cells[1]
        assert_eq(noteCell.text, "No catches saved yet. Fish with the pole on and they are counted here.")

        ns.Tabs.parent = nil
        local noParentDrawn = ns.Tabs.Refresh()
        assert_eq(noParentDrawn, 0)

        restore()
    end,
}