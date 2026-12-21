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
        cells = {},
        strings = {},
        itemID = nil,
    }

    function f:SetHeight(h)
        self.height = h
    end

    function f:SetScript(scriptName, handler)
        self.scripts[scriptName] = handler
    end

    function f:CreateFontString(justify, layer, template)
        local cell = {
            justify = justify,
            layer = layer,
            template = template,
            wordWrap = nil,
        }
        function cell:SetWordWrap(enabled)
            self.wordWrap = enabled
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
}