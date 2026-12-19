local ns = ...

-- PlanFrame over the fake client: the layout wiring, the refuse paths,
-- the dropdown menu, the toggle routing, PaneWidth, the size callbacks
-- and the Show/Hide/SyncLevels shells. A fresh module per test, matching
-- tests/mehloskills_planview_test.lua: a clean ns2 per loadfile so no
-- module state leaks between tests.
local function loadFrame()
    local ns2 = {}
    local picks = assert(loadfile("MehloSkills/PlanPicks.lua"))
    picks("MehloSkills", ns2)
    local chunk = loadfile("MehloSkills/PlanFrame.lua")
    assert(chunk, "cannot load MehloSkills/PlanFrame.lua")
    chunk("MehloSkills", ns2)
    local Frame = ns2.PlanFrame
    assert(type(Frame) == "table", "PlanFrame.lua did not define ns.PlanFrame")
    return ns2, Frame
end

-- A recording fake frame: every method a real client frame has, storing what it was told.
local function newFrame(kind)
    local f = { kind = kind, points = {}, scripts = {}, children = {} }
    function f:SetText(text) f.text = text end
    function f:GetText() return f.text or "" end
    function f:GetWidth() if f.width ~= nil then return f.width end return f end
    function f:SetPoint(point, rel, relPoint, x, y)
        f.points[#f.points + 1] = { point = point, rel = rel, relPoint = relPoint, x = x, y = y }
    end
    function f:SetHeight(h) f.height = h end function f:SetWidth(w) f.w = w end
    function f:SetSize(w, h) f.w = w; f.h = h end
    function f:Show() f.shown = true end function f:Hide() f.shown = false end
    function f:SetScript(name, fn) f.scripts[name] = fn end
    function f:SetScrollChild(child) f.scrollChild = child end
    if kind == "DropdownButton" then
        function f:SetupMenu(menuFn) f.menuFn = menuFn end
        function f:SetSelectionTranslator(translator) f.translator = translator end
        function f:GenerateMenu() f.generated = (f.generated or 0) + 1 end
    end
    function f:SetTextColor(r, g, b, a) f.textColor = { r = r, g = g, b = b, a = a } end
    function f:SetJustifyH(j) f.justifyH = j end
    function f:SetWordWrap(w) f.wrap = w end
    function f:CreateFontString(_, _, template)
        local child = newFrame("FontString")
        child.template = template
        f.children[#f.children + 1] = child
        return child
    end
    return f
end

-- Installs the fake client for one test and restores the globals after, so no fakes leak.
local function withClient(fn)
    local oldCreate = _G.CreateFrame
    _G.CreateFrame = function(kind, name, parent, template)
        local f = newFrame(kind)
        f.template = template
        f.parent = parent
        return f
    end
    fn()
    _G.CreateFrame = oldCreate
end

-- The last row with this anchor name, or nil: ClearAllPoints wipes
-- earlier rows, so the last one is the live anchor.
local function lastPoint(frame, point)
    for i = #frame.points, 1, -1 do
        local p = frame.points[i]
        if p.point == point then return p end
    end
    return nil
end

local tests = {}

function tests.create_wires_the_layout(_, assert_eq)
    withClient(function()
        local _, Frame = loadFrame()
        local parent = newFrame("Frame")
        local host = Frame.Create(parent, {})
        assert_eq(type(host) == "table", true, "Create answers a host table")
        -- The frame anchors to the parent's corners with the 8 inset.
        local tl = lastPoint(host.frame, "TOPLEFT")
        assert_eq(tl and tl.rel == parent and tl.relPoint == "TOPLEFT"
            and tl.x == 8 and tl.y == -30, true,
            "the frame sits at the parent top left with the 8 inset")
        local br = lastPoint(host.frame, "BOTTOMRIGHT")
        assert_eq(br and br.rel == parent and br.relPoint == "BOTTOMRIGHT"
            and br.x == -8 and br.y == 8, true,
            "the frame sits at the parent bottom right with the 8 inset")
        assert_eq(host.frame.shown, false, "the frame starts hidden")
        -- The top line texts.
        assert_eq(host.lead.text, "Plan the next", "the lead text reads Plan the next")
        assert_eq(host.lead.template, "GameFontNormal", "the lead uses the gold font object")
        assert_eq(host.tail.text, "skill points", "the tail text reads skill points")
        assert_eq(host.tail.template, "GameFontNormal", "the tail uses the gold font object")
        assert_eq(host.hint.text,
            "Professions checked below. Everything you hold is used once.",
            "the hint text names the pane rules")
        -- The dropdown: template and size.
        assert_eq(host.drop.template, "WowStyle1DropdownTemplate",
            "the dropdown uses the WowStyle1 dropdown template")
        assert_eq(host.drop.w == 70 and host.drop.h == 22, true,
            "the dropdown is 70 by 22")
        -- The pane anchors.
        assert_eq(host.left.anchor, "ANCHOR_LEFT", "the left pane tips left")
        assert_eq(host.right.anchor, "ANCHOR_RIGHT", "the right pane tips right")
        -- The left box spans from the frame's top left to the frame bottom centre.
        local lbTl = lastPoint(host.left.box, "TOPLEFT")
        assert_eq(lbTl and lbTl.rel == host.frame and lbTl.relPoint == "TOPLEFT"
            and lbTl.x == 0 and lbTl.y == -30, true,
            "the left box hangs from the frame top left")
        local lbBr = lastPoint(host.left.box, "BOTTOMRIGHT")
        assert_eq(lbBr and lbBr.rel == host.frame and lbBr.relPoint == "BOTTOM"
            and lbBr.x == -3 and lbBr.y == 0, true,
            "the left box ends at the frame bottom centre")
        -- The right box spans from the frame's top centre to the bottom right.
        local rbTl = lastPoint(host.right.box, "TOPLEFT")
        assert_eq(rbTl and rbTl.rel == host.frame and rbTl.relPoint == "TOP"
            and rbTl.x == 3 and rbTl.y == -30, true,
            "the right box hangs from the frame top centre")
        local rbBr = lastPoint(host.right.box, "BOTTOMRIGHT")
        assert_eq(rbBr and rbBr.rel == host.frame and rbBr.relPoint == "BOTTOMRIGHT"
            and rbBr.x == 0 and rbBr.y == 0, true,
            "the right box ends at the frame bottom right")
        -- The scroll frames: the left one clears the 26 high headers, the
        -- right one starts right at the top, and both share the other insets.
        local lsTl = lastPoint(host.left.scroll, "TOPLEFT")
        assert_eq(lsTl and lsTl.x == 8 and lsTl.y == -26, true,
            "the left scroll starts 26 down inside the left box")
        local rsTl = lastPoint(host.right.scroll, "TOPLEFT")
        assert_eq(rsTl and rsTl.x == 8 and rsTl.y == -8, true,
            "the right scroll starts 8 down inside the right box")
        assert_eq(lastPoint(host.left.scroll, "BOTTOMRIGHT").x, -24,
            "the left scroll leaves 24 for the scrollbar")
        assert_eq(lastPoint(host.left.scroll, "BOTTOMRIGHT").y, 4,
            "the left scroll ends 4 above the box bottom")
        assert_eq(lastPoint(host.right.scroll, "BOTTOMRIGHT").x, -24,
            "the right scroll leaves 24 for the scrollbar")
        assert_eq(lastPoint(host.right.scroll, "BOTTOMRIGHT").y, 4,
            "the right scroll ends 4 above the box bottom")
        assert_eq(host.left.scroll.template, "UIPanelScrollFrameTemplate",
            "the left scroll uses the standard scroll frame template")
        assert_eq(host.right.scroll.template, "UIPanelScrollFrameTemplate",
            "the right scroll uses the standard scroll frame template")
        assert_eq(host.left.scroll.scrollChild == host.left.child, true,
            "the left scroll holds the left pane child")
        assert_eq(host.right.scroll.scrollChild == host.right.child, true,
            "the right scroll holds the right pane child")
        assert_eq(host.left.scroll.scrollBarHideable, true,
            "the left scrollbar is hideable")
        assert_eq(host.right.scroll.scrollBarHideable, true,
            "the right scrollbar is hideable")
        -- The left box carries both headers, in creation order.
        assert_eq(#host.left.box.children, 2, "the left box owns two font strings")
        assert_eq(host.left.box.children[1].text, "Plan, in pick order",
            "the left header reads Plan, in pick order")
        assert_eq(host.left.box.children[2].text, "Skill now to target",
            "the right header reads Skill now to target")
    end)
end

function tests.create_refuses_bad_input(_, assert_eq)
    local _, Frame = loadFrame()
    local parent = newFrame("Frame")
    -- Without a client Create answers nil instead of throwing.
    local oldCreate = _G.CreateFrame
    _G.CreateFrame = nil
    local ok, err = pcall(function()
        assert_eq(Frame.Create(parent, {}), nil, "Create without CreateFrame returns nil")
    end)
    _G.CreateFrame = oldCreate
    assert_eq(ok, true, "Create without a client does not throw: " .. tostring(err))
    withClient(function()
        assert_eq(Frame.Create(nil, {}), nil, "Create without a parent returns nil")
        local host = Frame.Create(parent, nil)
        assert_eq(type(host) == "table", true, "Create with nil hooks still builds the host")
    end)
end

function tests.dropdown_menu_lists_choices(_, assert_eq)
    withClient(function()
        local ns2, Frame = loadFrame()
        -- A recording fake root: each CreateRadio lands as a row.
        local root = { rows = {} }
        function root:CreateRadio(label, isSelected, setSelected, value)
            self.rows[#self.rows + 1] = { label = label, isSelected = isSelected,
                setSelected = setSelected, value = value }
        end
        local chosen = {}
        local hooks = {
            getLevels = function() return 20 end,
            onLevels = function(n) chosen[#chosen + 1] = n end,
        }
        local host = Frame.Create(newFrame("Frame"), hooks)
        -- The translator renders the choice data as its label.
        assert_eq(host.drop.translator({ data = 20 }), "20",
            "the translator renders the level count as its text")
        host.drop.menuFn(nil, root)
        assert_eq(#root.rows, 4, "the menu offers four choices")
        assert_eq(root.rows[1].label == "5" and root.rows[2].label == "10"
            and root.rows[3].label == "20" and root.rows[4].label == "50", true,
            "the menu lists 5, 10, 20 and 50 in order")
        -- Only the row matching the saved level count reports selected.
        for i = 1, 4 do
            local expected = (root.rows[i].value == 20)
            assert_eq(root.rows[i].isSelected(root.rows[i].value), expected,
                "the row for " .. root.rows[i].label .. " answers selected as expected")
        end
        -- Picking a row routes through the onLevels hook.
        root.rows[2].setSelected(10)
        assert_eq(#chosen == 1 and chosen[1] == 10, true,
            "picking the 10 row calls onLevels with 10")
        -- Without getLevels no row counts as selected.
        local quiet = Frame.Create(newFrame("Frame"), {})
        quiet.drop.menuFn(nil, root)
        assert_eq(#root.rows, 8, "a second build adds four more rows")
        for i = 5, 8 do
            assert_eq(root.rows[i].isSelected(root.rows[i].value), false,
                "without getLevels the row for " .. root.rows[i].label .. " answers not selected")
        end
        -- Without PlanPicks the menu builds empty and nothing throws.
        ns2.PlanPicks = nil
        local bare = Frame.Create(newFrame("Frame"), hooks)
        local emptyRoot = { rows = {} }
        function emptyRoot:CreateRadio() self.rows[#self.rows + 1] = true end
        local menuOk, menuErr = pcall(function()
            bare.drop.menuFn(nil, emptyRoot)
        end)
        assert_eq(menuOk, true, "the menu without PlanPicks does not throw: " .. tostring(menuErr))
        assert_eq(#emptyRoot.rows, 0, "the menu without PlanPicks has no rows")
    end)
end

function tests.toggle_hook_route(_, assert_eq)
    withClient(function()
        local _, Frame = loadFrame()
        local toggles = {}
        local host = Frame.Create(newFrame("Frame"), {
            onToggle = function(guid, profession, checked)
                toggles[#toggles + 1] = { guid, profession, checked }
            end,
        })
        host.left.onToggle("G1", "Mining", true)
        assert_eq(#toggles == 1 and toggles[1][1] == "G1" and toggles[1][2] == "Mining"
            and toggles[1][3] == true, true,
            "the left pane toggle routes guid, profession and checked state")
        host.right.onToggle("G2", "Alchemy", false)
        assert_eq(#toggles == 2 and toggles[2][1] == "G2" and toggles[2][2] == "Alchemy"
            and toggles[2][3] == false, true,
            "the right pane toggle routes the same three arguments")
        -- With no onToggle hook the pane callback stays silent and answers nil.
        local silent = Frame.Create(newFrame("Frame"), {})
        local ok, value = pcall(silent.left.onToggle, "G1", "Mining", true)
        assert_eq(ok, true, "the left toggle without a hook does not throw")
        assert_eq(value, nil, "the left toggle without a hook answers nil")
        ok, value = pcall(silent.right.onToggle, "G1", "Mining", true)
        assert_eq(ok, true, "the right toggle without a hook does not throw")
        assert_eq(value, nil, "the right toggle without a hook answers nil")
    end)
end

function tests.pane_width_guards(_, assert_eq)
    withClient(function()
        local _, Frame = loadFrame()
        local host = Frame.Create(newFrame("Frame"), {})
        -- A real measurement passes through.
        host.left.scroll.width = 300
        assert_eq(Frame.PaneWidth(host.left), 300, "a 300 wide scroll answers 300")
        -- Zero and negative widths are not measurements.
        host.left.scroll.width = 0
        assert_eq(Frame.PaneWidth(host.left), nil, "a zero width scroll answers nil")
        host.left.scroll.width = -5
        assert_eq(Frame.PaneWidth(host.left), nil, "a negative width scroll answers nil")
        -- A stub whose GetWidth answers with the frame itself is no measurement.
        host.left.scroll.GetWidth = function(self) return self end
        assert_eq(Frame.PaneWidth(host.left), nil,
            "a stub GetWidth answering itself gives nil")
        -- A throwing GetWidth collapses to nil too.
        host.left.scroll.GetWidth = function() error("x") end
        assert_eq(Frame.PaneWidth(host.left), nil,
            "a throwing GetWidth gives nil")
        -- Junk panes answer nil.
        assert_eq(Frame.PaneWidth(nil), nil, "a nil pane answers nil")
        assert_eq(Frame.PaneWidth({}), nil, "a pane without a scroll answers nil")
    end)
end

function tests.size_callbacks(_, assert_eq)
    withClient(function()
        local _, Frame = loadFrame()
        local host = Frame.Create(newFrame("Frame"), {})
        local calls = 0
        host.onSize = function() calls = calls + 1 end
        -- A real width resizes the child and reports once.
        host.left.scroll.width = 410
        host.left.scroll.scripts.OnSizeChanged(host.left.scroll)
        assert_eq(host.left.child.w, 410, "the left child takes the scroll width")
        assert_eq(calls, 1, "one scroll resize reports one onSize call")
        -- A width of 0 is no measurement: the child keeps its width,
        -- but the geometry change still reports.
        host.left.scroll.width = 0
        host.left.scroll.scripts.OnSizeChanged(host.left.scroll)
        assert_eq(host.left.child.w, 410, "a zero width leaves the child width alone")
        assert_eq(calls, 2, "a zero width scroll resize still reports")
        -- The outer frame reports through the same callback.
        host.frame.scripts.OnSizeChanged(host.frame)
        assert_eq(calls, 3, "the frame resize reports one more onSize call")
        -- With no onSize hook nothing throws.
        host.onSize = nil
        local ok = pcall(function()
            host.left.scroll.scripts.OnSizeChanged(host.left.scroll)
            host.frame.scripts.OnSizeChanged(host.frame)
        end)
        assert_eq(ok, true, "the size scripts without onSize do not throw")
    end)
end

function tests_show_hide_sync(_, assert_eq)
    withClient(function()
        local _, Frame = loadFrame()
        local host = Frame.Create(newFrame("Frame"), {})
        Frame.Show(host)
        assert_eq(host.frame.shown, true, "Show shows the frame")
        Frame.Hide(host)
        assert_eq(host.frame.shown, false, "Hide hides the frame")
        -- SyncLevels rebuilds the dropdown menu.
        host.drop.generated = 0
        Frame.SyncLevels(host)
        assert_eq(host.drop.generated, 1, "SyncLevels rebuilds the menu once")
        -- Junk hosts stay quiet.
        local ok = pcall(function()
            Frame.Show(nil)
            Frame.Hide(nil)
            Frame.SyncLevels(nil)
            Frame.Show({})
            Frame.Hide({})
            Frame.SyncLevels({})
        end)
        assert_eq(ok, true, "Show, Hide and SyncLevels do not throw on junk hosts")
    end)
end

return tests
