local ns = ...

-- PlanView over the fake client: the row layout with gaps and wrapping,
-- the column rows, the check boxes, the pooled frames, the tooltip
-- wiring and the safe junk paths. A fresh module per test, matching
-- tests/mehloskills_profpaneview_test.lua: a clean ns2 per loadfile so
-- no module state leaks between tests.
local function loadView()
    local ns2 = {}
    local chunk = loadfile("MehloSkills/PlanView.lua")
    assert(chunk, "cannot load MehloSkills/PlanView.lua")
    chunk("MehloSkills", ns2)
    local View = ns2.PlanView
    assert(type(View) == "table", "PlanView.lua did not define ns.PlanView")
    return ns2, View
end

-- A recording fake frame: every method a real client frame has, storing what it was told.
local function newFrame(kind)
    local f = { kind = kind, points = {}, scripts = {} }
    function f:SetText(text) f.text = text end
    function f:GetText() return f.text or "" end
    -- 14 per line: one line plus one extra per newline in the text.
    function f:GetStringHeight()
        local _, n = string.gsub(f.text or "", "\n", "")
        return 14 * (1 + n)
    end
    function f:GetStringWidth() return 6 * #(f.text or "") end
    function f:SetPoint(point, rel, relPoint, x, y)
        f.points[#f.points + 1] = { point = point, rel = rel, relPoint = relPoint, x = x, y = y }
    end
    function f:ClearAllPoints() f.points = {} end
    function f:SetHeight(h) f.height = h end function f:SetWidth(w) f.w = w end
    function f:SetSize(w, h) f.w = w; f.h = h end
    function f:Show() f.shown = true end function f:Hide() f.shown = false end
    function f:SetScript(name, fn) f.scripts[name] = fn end
    function f:EnableMouse(flag) f.mouse = flag end
    function f:SetColorTexture(r, g, b, a) f.color = { r, g, b, a } end
    function f:SetJustifyH(j) f.justifyH = j end
    function f:SetWordWrap(w) f.wrap = w end
    function f:SetFontObject(o) f.fontObject = o end
    function f:SetTextColor(r, g, b) f.color = { r = r, g = g, b = b } end
    function f:SetChecked(v) f.checked = v end
    function f:GetChecked() return f.checked end
    function f:SetEnabled(v) f.enabled = v end
    function f:Enable() f.enabled = true end
    function f:Disable() f.enabled = false end
    function f:CreateTexture() return newFrame("Texture") end
    function f:CreateFontString() return newFrame("FontString") end
    return f
end

-- A recording fake tooltip: calls land in .calls rows as { op, args }.
local function newTooltip()
    local tt = { calls = {} }
    local function rec(op, ...)
        local args = { ... }
        tt.calls[#tt.calls + 1] = { op = op, args = args }
    end
    function tt:SetOwner(owner, anchor) rec("SetOwner", owner, anchor) end
    function tt:SetHyperlink(link) rec("SetHyperlink", link) end
    function tt:AddLine(...) rec("AddLine", ...) end
    function tt:AddDoubleLine(...) rec("AddDoubleLine", ...) end
    function tt:Show() rec("Show") end function tt:Hide() rec("Hide") end
    return tt
end

-- Installs the fake client for one test and restores the globals after, so no fakes leak.
local function withClient(fn)
    local oldCreate, oldTooltip = _G.CreateFrame, _G.GameTooltip
    _G.CreateFrame = function(kind, name, parent, template) return newFrame(kind) end
    local tt = newTooltip()
    _G.GameTooltip = tt
    fn(tt)
    _G.CreateFrame, _G.GameTooltip = oldCreate, oldTooltip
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

-- A pane with fresh state and a fake child frame.
local function newPane()
    return { child = newFrame("Frame"), state = {}, anchor = "ANCHOR_RIGHT" }
end

local tests = {}

function tests.plain_rows_and_gaps(_, assert_eq)
    withClient(function()
        local _, View = loadView()
        local pane = newPane()
        local height = View.Draw(pane, {
            { left = "A" },
            { left = "B", gap = 10 },
            { left = "C", right = "R" },
        }, 300)
        assert_eq(lastPoint(pane.state.pool[1], "TOPLEFT").y, 0, "the first row sits at the top")
        -- Row 1 is 16 high, then the gap costs 10, so row 2 starts at -26.
        assert_eq(lastPoint(pane.state.pool[2], "TOPLEFT").y, -26, "the second row sits after the gap")
        assert_eq(lastPoint(pane.state.pool[3], "TOPLEFT").y, -42, "the third row sits after row 2")
        for i = 1, 3 do
            assert_eq(pane.state.pool[i].height, 16, "row " .. i .. " is 16 high")
        end
        -- 16 + 10 + 16 + 16 is 58, and the padding adds 4, so 62.
        assert_eq(height, 62, "the returned height is 58 plus the 4 padding")
        -- A gap on the first row is ignored, whatever it says.
        local solo = newPane()
        local soloHeight = View.Draw(solo, { { left = "A", gap = 50 } }, 300)
        assert_eq(lastPoint(solo.state.pool[1], "TOPLEFT").y, 0, "the first row ignores its gap")
        assert_eq(soloHeight, 20, "a single row answers 16 plus the 4 padding")
    end)
end

function tests.right_drops_under_long_left(_, assert_eq)
    withClient(function()
        local _, View = loadView()
        local pane = newPane()
        -- Avail is 296; 240 + 60 + 8 is 308, so the right text drops.
        local long = View.Draw(pane, { { left = string.rep("a", 40), right = string.rep("b", 10) } }, 300)
        local frame = pane.state.pool[1]
        assert_eq(frame.height, 32, "the dropped right text makes the row 32 tall")
        local p = lastPoint(frame.right, "TOPRIGHT")
        assert_eq(p and p.y == -16, true, "the dropped right text sits on the second line")
        assert_eq(long, 36, "the dropped row costs 32 plus the 4 padding")
        -- A short pair fits: 6 + 6 + 8 stays under 296.
        local short = newPane()
        View.Draw(short, { { left = "A", right = "R" } }, 300)
        local sframe = short.state.pool[1]
        assert_eq(sframe.height, 16, "the fitting row stays 16 tall")
        p = lastPoint(sframe.right, "TOPRIGHT")
        assert_eq(p and p.y == 0, true, "the fitting right text stays on the line")
    end)
end

function tests.note_and_style_colours(_, assert_eq)
    withClient(function()
        local _, View = loadView()
        local pane = newPane()
        View.Draw(pane, { { style = "note", left = string.rep("a", 100) } }, 300)
        local frame = pane.state.pool[1]
        assert_eq(frame.left.wrap, true, "a note wraps its text")
        -- Width 300 minus xLeft 0 minus the 4 margin is 296.
        assert_eq(frame.left.w, 296, "the note width is the pane minus the margin")
        assert_eq(frame.left.color.r == 0.6 and frame.left.color.g == 0.6 and frame.left.color.b == 0.6, true,
            "a note is drawn dim grey")
        -- Fake text height is 14, so the row floors at 16.
        assert_eq(frame.height, 16, "a one line note is 16 high")
        local function drawStyle(style)
            local p = newPane()
            View.Draw(p, { { style = style, left = "x" } }, 300)
            return p.state.pool[1].left
        end
        local warn = drawStyle("warn")
        assert_eq(warn.color.r == 1 and warn.color.g == 0.72 and warn.color.b == 0.3, true,
            "a warn row is drawn amber")
        local heading = drawStyle("heading")
        assert_eq(heading.color.r == 1 and heading.color.g == 0.82 and heading.color.b == 0, true,
            "a heading row is drawn gold")
        assert_eq(heading.fontObject, "GameFontNormal", "a heading row uses the normal font")
        local bad = drawStyle("bad")
        assert_eq(bad.color.r == 1 and bad.color.g == 0.25 and bad.color.b == 0.25, true,
            "a bad row is drawn red")
        local plain = drawStyle(nil)
        assert_eq(plain.color.r == 1 and plain.color.g == 1 and plain.color.b == 1, true,
            "a styleless row is drawn white")
        assert_eq(plain.fontObject, "GameFontHighlight", "a styleless row uses the highlight font")
    end)
end

function tests.column_rows(_, assert_eq)
    withClient(function()
        local _, View = loadView()
        -- Wide pane: 90 + 200 + 12 is 302, under 396, so one line.
        local wide = newPane()
        local wideHeight = View.Draw(wide, { { left = "20 Coarse Stone", mid = "M", right = "T" } }, 400)
        local frame = wide.state.pool[1]
        assert_eq(wideHeight, 20, "the wide column row answers 16 plus the 4 padding")
        assert_eq(frame.height, 16, "the wide column row is 16 high")
        assert_eq(frame.left.w, 188, "the left string width is 396 minus the 208 column space")
        assert_eq(frame.left.wrap, false, "the wide left string does not wrap")
        assert_eq(frame.mid.text, "M", "the mid string holds the mid text")
        local mp = lastPoint(frame.mid, "TOPRIGHT")
        assert_eq(mp and mp.x == -104 and mp.y == 0, true, "the mid column sits 104 from the right")
        assert_eq(frame.mid.w, 100, "the mid column is 100 wide")
        local rp = lastPoint(frame.right, "TOPRIGHT")
        assert_eq(rp and rp.x == -4 and rp.y == 0, true, "the right column sits 4 from the right")
        assert_eq(frame.right.w, 100, "the right column is 100 wide")
        -- Narrow pane: 302 beats 246, so the columns drop under the wrapped text.
        local narrow = newPane()
        View.Draw(narrow, { { left = "20 Coarse Stone", mid = "M", right = "T" } }, 250)
        local nframe = narrow.state.pool[1]
        assert_eq(nframe.left.wrap, true, "the narrow left string wraps")
        local lp = lastPoint(nframe.left, "TOPLEFT")
        assert_eq(lp ~= nil and lp.x ~= nil and lp.y == 0, true, "the narrow left string is anchored at the row top")
        assert_eq(nframe.left.w, 246, "the narrow left string spans the avail width")
        mp = lastPoint(nframe.mid, "TOPRIGHT")
        assert_eq(mp and mp.y == -16, true, "the narrow mid column drops a line")
        rp = lastPoint(nframe.right, "TOPRIGHT")
        assert_eq(rp and rp.y == -16, true, "the narrow right column drops a line")
        assert_eq(nframe.height, 32, "the narrow column row is 32 tall")
        -- A missing right text hides the right column.
        local bare = newPane()
        View.Draw(bare, { { left = "20 Coarse Stone", mid = "M" } }, 400)
        assert_eq(bare.state.pool[1].right.shown, false, "a column row without right hides the right string")
    end)
end

function tests.check_box_rows(_, assert_eq)
    withClient(function()
        local _, View = loadView()
        local pane = newPane()
        local row = { left = "Mining", right = "117 to 137", indent = 8,
            check = { guid = "G1", profession = "Mining", checked = true, enabled = true } }
        View.Draw(pane, { row }, 300)
        local frame = pane.state.pool[1]
        local check = frame.check
        assert_eq(type(check) == "table", true, "a check row builds a check box")
        -- Drawing again reuses the very same check box table.
        View.Draw(pane, { row }, 300)
        assert_eq(pane.state.pool[1].check == check, true, "the check box is created once and reused")
        assert_eq(check.checked, true, "the check box reflects the row checked state")
        assert_eq(check.enabled, true, "the check box reflects the row enabled state")
        local cp = lastPoint(check, "TOPLEFT")
        assert_eq(cp and cp.x == 8 and cp.y == 2, true, "the check box sits at the row indent, 2 down")
        local lp = lastPoint(frame.left, "TOPLEFT")
        assert_eq(lp and lp.x == 32 and lp.y == -2, true, "the left text clears the 24 wide box")
        assert_eq(frame.height, 20, "a check row floors at 20 high")
        -- A disabled box stays disabled.
        local off = newPane()
        View.Draw(off, { { left = "M", check = { guid = "G", profession = "P", checked = true, enabled = false } } }, 300)
        assert_eq(off.state.pool[1].check.enabled, false, "a disabled row makes a disabled box")
        -- A row without a check hides the box the frame already owns.
        local bare = newPane()
        View.Draw(bare, { row }, 300)
        View.Draw(bare, { { left = "plain" } }, 300)
        assert_eq(bare.state.pool[1].check.shown, false, "a plain row hides the leftover check box")
        -- Clicking routes through the pane callback with the row check data.
        local toggles = {}
        pane.onToggle = function(guid, profession, checked)
            toggles[#toggles + 1] = { guid, profession, checked }
        end
        View.Draw(pane, { row }, 300)
        check = pane.state.pool[1].check
        check.GetChecked = function() return true end
        check.scripts.OnClick(check)
        assert_eq(toggles[1][1] == "G1" and toggles[1][2] == "Mining" and toggles[1][3] == true, true,
            "the click reports guid, profession and the checked state")
        -- A pane with no onToggle must not throw on click.
        local silent = newPane()
        View.Draw(silent, { row }, 300)
        silent.state.pool[1].check.scripts.OnClick(silent.state.pool[1].check)
    end)
end

function tests.pool_reuse_hides_extras(_, assert_eq)
    withClient(function()
        local _, View = loadView()
        local pane = newPane()
        View.Draw(pane, { { left = "1" }, { left = "2" }, { left = "3" } }, 300)
        local first = pane.state.pool[1]
        assert_eq(#pane.state.pool, 3, "the pool grew to three frames")
        View.Draw(pane, { { left = "only" } }, 300)
        assert_eq(pane.state.pool[1] == first, true, "the first frame is reused")
        for i = 2, 3 do
            assert_eq(pane.state.pool[i].shown, false, "extra frame " .. i .. " is hidden")
            assert_eq(pane.state.pool[i].rowData == nil, true, "extra frame " .. i .. " has no row data")
            assert_eq(pane.state.pool[i].itemID == nil, true, "extra frame " .. i .. " has no item")
            assert_eq(pane.state.pool[i].mouse, false, "extra frame " .. i .. " releases the mouse")
        end
    end)
end

function tests.mouse_arming(_, assert_eq)
    withClient(function()
        local _, View = loadView()
        local pane = newPane()
        View.Draw(pane, {
            { left = "item", itemID = 2841 },
            { left = "tip", tip = { title = "T" } },
            { left = "plain" },
        }, 300)
        local item, tip, plain = pane.state.pool[1], pane.state.pool[2], pane.state.pool[3]
        assert_eq(item.mouse, true, "an item row takes the mouse")
        assert_eq(item.itemID, 2841, "the item row keeps the item id")
        assert_eq(tip.mouse, true, "a tip row takes the mouse")
        assert_eq(plain.mouse, false, "a plain row releases the mouse")
    end)
end

function tests.rule_rows(_, assert_eq)
    withClient(function()
        local _, View = loadView()
        local pane = newPane()
        local height = View.Draw(pane, { { left = "Total", rule = true }, { left = "next" } }, 300)
        local frame = pane.state.pool[1]
        assert_eq(frame.rule.shown, true, "a rule row shows its rule texture")
        assert_eq(frame.height, 20, "a rule row is 16 plus the 4 rule space")
        assert_eq(lastPoint(pane.state.pool[2], "TOPLEFT").y, -20, "the next row starts under the rule")
        local lp = lastPoint(frame.left, "TOPLEFT")
        assert_eq(lp and lp.y == -4, true, "the rule row text sits 4 down under the line")
        -- 20 + 16 is 36, plus the 4 padding, so 40.
        assert_eq(height, 40, "the returned height matches the hand arithmetic")
    end)
end

function tests.item_hover_uses_pane_anchor(_, assert_eq)
    withClient(function(tt)
        local _, View = loadView()
        local pane = newPane()
        pane.anchor = "ANCHOR_LEFT"
        View.Draw(pane, { { left = "item", itemID = 100 } }, 300)
        local frame = pane.state.pool[1]
        frame.scripts.OnEnter(frame)
        assert_eq(#tt.calls, 3, "OnEnter makes the three tooltip calls")
        assert_eq(tt.calls[1].op == "SetOwner" and tt.calls[1].args[1] == frame
            and tt.calls[1].args[2] == "ANCHOR_LEFT", true,
            "the tooltip is owned by the frame at the pane anchor")
        assert_eq(tt.calls[2].op == "SetHyperlink" and tt.calls[2].args[1] == "item:100", true,
            "the tooltip links to item 100")
        assert_eq(tt.calls[3].op, "Show", "the tooltip is shown")
        frame.scripts.OnLeave(frame)
        assert_eq(tt.calls[4].op, "Hide", "OnLeave hides the tooltip")
    end)
end

function tests.text_tip_rendering(_, assert_eq)
    withClient(function(tt)
        local _, View = loadView()
        local pane = newPane()
        View.Draw(pane, { { left = "tip", tip = { title = "T", icon = 134, lines = { "a" },
            blocks = { { heading = "H", rows = { { "l", "r" } }, total = { "Total", "5" } } }, foot = "F" } } }, 300)
        local frame = pane.state.pool[1]
        frame.scripts.OnEnter(frame)
        local c = tt.calls
        assert_eq(#c, 10, "the full tip makes ten tooltip calls")
        assert_eq(c[1].op == "SetOwner" and c[1].args[1] == frame and c[1].args[2] == "ANCHOR_RIGHT", true,
            "the tip is owned by the frame at the pane anchor")
        assert_eq(c[2].op == "AddLine" and c[2].args[1] == "|T134:16|t T"
            and c[2].args[2] == 1 and c[2].args[3] == 0.82 and c[2].args[4] == 0, true,
            "the titled icon line is drawn gold")
        assert_eq(c[3].op == "AddLine" and c[3].args[1] == "a"
            and c[3].args[2] == 1 and c[3].args[3] == 1 and c[3].args[4] == 1 and c[3].args[5] == true, true,
            "a tip line wraps in white")
        assert_eq(c[4].op == "AddLine" and c[4].args[1] == " ", true, "a spacer opens each block")
        assert_eq(c[5].op == "AddLine" and c[5].args[1] == "H"
            and c[5].args[2] == 1 and c[5].args[3] == 0.82 and c[5].args[4] == 0, true,
            "the block heading is drawn gold")
        assert_eq(c[6].op == "AddDoubleLine" and c[6].args[1] == "l" and c[6].args[2] == "r"
            and c[6].args[3] == 1 and c[6].args[4] == 1 and c[6].args[5] == 1
            and c[6].args[6] == 1 and c[6].args[7] == 1 and c[6].args[8] == 1, true,
            "a block row is drawn white on white")
        assert_eq(c[7].op == "AddDoubleLine" and c[7].args[1] == "Total" and c[7].args[2] == "5"
            and c[7].args[3] == 1 and c[7].args[4] == 0.82 and c[7].args[5] == 0
            and c[7].args[6] == 1 and c[7].args[7] == 0.82 and c[7].args[8] == 0, true,
            "the block total is drawn gold on both sides")
        assert_eq(c[8].op == "AddLine" and c[8].args[1] == " ", true, "a spacer opens the footer")
        assert_eq(c[9].op == "AddLine" and c[9].args[1] == "F"
            and c[9].args[2] == 0.6 and c[9].args[3] == 0.6 and c[9].args[4] == 0.6
            and c[9].args[5] == true, true,
            "the footer line wraps in dim grey")
        assert_eq(c[10].op, "Show", "the tip is shown last")
        -- A title with no icon is drawn plain, without the texture code.
        local bare = newTooltip()
        local old = _G.GameTooltip
        _G.GameTooltip = bare
        View.ShowTip(frame, "ANCHOR_RIGHT", { title = "T" })
        _G.GameTooltip = old
        assert_eq(#bare.calls, 3, "a bare title makes three tooltip calls")
        assert_eq(bare.calls[2].op == "AddLine" and bare.calls[2].args[1] == "T"
            and bare.calls[2].args[2] == 1 and bare.calls[2].args[3] == 0.82 and bare.calls[2].args[4] == 0, true,
            "a title without an icon is drawn gold without the texture code")
        -- A frame with no anchorPoint falls back to ANCHOR_RIGHT.
        local fallback = newTooltip()
        _G.GameTooltip = fallback
        View.ShowRowTip({ rowData = { tip = { title = "T" } } })
        _G.GameTooltip = old
        assert_eq(fallback.calls[1].op == "SetOwner" and fallback.calls[1].args[2] == "ANCHOR_RIGHT", true,
            "a frame without an anchor point falls back to ANCHOR_RIGHT")
    end)
end

function tests.junk_input_paths(_, assert_eq)
    withClient(function()
        local _, View = loadView()
        assert_eq(View.Draw(nil, {}, 100) == nil, true, "a nil pane draws nothing")
        assert_eq(View.Draw(newPane(), "x", 100) == nil, true, "junk rows draw nothing")
        -- Without a client Draw answers nil instead of throwing.
        local oldCreate = _G.CreateFrame
        _G.CreateFrame = nil
        local ok, err = pcall(function()
            assert_eq(View.Draw(newPane(), { { left = "a" } }, 100) == nil, true,
                "Draw without CreateFrame returns nil")
        end)
        _G.CreateFrame = oldCreate
        assert_eq(ok, true, "Draw without a client does not throw: " .. tostring(err))
        -- Non table rows are skipped; the good row still draws.
        local pane = newPane()
        local height = View.Draw(pane, { "x", 5, { left = "ok" } }, 300)
        assert_eq(type(height) == "number", true, "junk rows do not break the draw")
        assert_eq(pane.state.pool[3].left.text, "ok", "the good row still draws its text")
        -- A junk width counts as 240: 240 + 60 + 8 beats 236, so it drops.
        local narrow = newPane()
        View.Draw(narrow, { { left = string.rep("a", 40), right = string.rep("b", 10) } }, "x")
        assert_eq(narrow.state.pool[1].height, 32, "a junk width behaves like 240 and drops the right text")
    end)
end

function tests.hide_everything(_, assert_eq)
    withClient(function(tt)
        local _, View = loadView()
        local pane = newPane()
        View.Draw(pane, { { left = "1" }, { left = "2" } }, 300)
        View.Hide(pane)
        assert_eq(pane.state.pool[1].shown, false, "Hide hides the first pooled frame")
        assert_eq(pane.state.pool[2].shown, false, "Hide hides the second pooled frame")
        local last = tt.calls[#tt.calls]
        assert_eq(last and last.op == "Hide", true, "Hide hides the game tooltip")
        -- Hide must not throw on junk input, whatever the caller kept.
        View.Hide(nil)
        View.Hide({})
    end)
end

function tests.long_lists(_, assert_eq)
    withClient(function()
        local _, View = loadView()
        local pane = newPane()
        local rows = {}
        for i = 1, 500 do
            rows[i] = { left = "row" }
        end
        local height = View.Draw(pane, rows, 300)
        assert_eq(height, 8004, "500 rows of 16 plus the 4 padding is 8004")
        assert_eq(#pane.state.pool, 500, "the pool holds 500 frames")
        -- Drawing 3 rows afterwards hides the other 497.
        View.Draw(pane, { { left = "a" }, { left = "b" }, { left = "c" } }, 300)
        local hidden = 0
        for i = 1, #pane.state.pool do
            if not pane.state.pool[i].shown then
                hidden = hidden + 1
            end
        end
        assert_eq(hidden, 497, "drawing 3 rows hides the other 497 frames")
    end)
end

-- The pool is bounded by the longest list ever drawn and is reused, so
-- a long plan costs its frames once and shorter plans only hide them.
function tests.pool_never_exceeds_the_longest_plan_drawn(_, assert_eq)
    withClient(function()
        local _, View = loadView()
        local pane = newPane()
        local function plainRows(n)
            local rows = {}
            for i = 1, n do
                rows[i] = { left = "row " .. i }
            end
            return rows
        end
        -- The first, longest draw grows the pool to exactly the row count.
        View.Draw(pane, plainRows(300), 400)
        assert_eq(#pane.state.pool, 300, "the first 300 row draw grows the pool to 300")
        local first, last = pane.state.pool[1], pane.state.pool[300]
        -- A shorter draw hides the leftovers but keeps every frame.
        View.Draw(pane, plainRows(10), 400)
        assert_eq(#pane.state.pool, 300, "drawing 10 rows keeps the pool at 300")
        for i = 11, 300 do
            assert_eq(pane.state.pool[i].shown, false, "frame " .. i .. " is hidden by the short draw")
        end
        for i = 1, 10 do
            assert_eq(pane.state.pool[i].shown, true, "frame " .. i .. " is shown by the short draw")
        end
        -- Redrawing the long plan twice reuses the same frames, never new ones.
        View.Draw(pane, plainRows(300), 400)
        assert_eq(#pane.state.pool, 300, "the second 300 row draw keeps the pool at 300")
        assert_eq(pane.state.pool[1] == first and pane.state.pool[300] == last, true,
            "the second long draw reuses the same end frames")
        View.Draw(pane, plainRows(300), 400)
        assert_eq(#pane.state.pool, 300, "the third 300 row draw keeps the pool at 300")
        assert_eq(pane.state.pool[1] == first and pane.state.pool[300] == last, true,
            "the third long draw still reuses the same end frames")
        -- A mixed 150 row plan with check boxes and column rows also stays inside the pool.
        local mixed = {}
        for i = 1, 150 do
            if i % 3 == 0 then
                mixed[i] = { left = "Mining", right = "117 to 137", indent = 8,
                    check = { guid = "G" .. i, profession = "Mining", checked = true, enabled = true } }
            elseif i % 3 == 1 then
                mixed[i] = { left = "20 Coarse Stone", mid = "M", right = "T" }
            else
                mixed[i] = { left = "row " .. i }
            end
        end
        View.Draw(pane, mixed, 400)
        assert_eq(#pane.state.pool, 300, "the mixed 150 row draw keeps the pool at 300")
        assert_eq(pane.state.pool[1] == first and pane.state.pool[300] == last, true,
            "the mixed draw still reuses the same end frames")
        -- One row more than ever drawn grows the pool by exactly one, no more.
        View.Draw(pane, plainRows(301), 400)
        assert_eq(#pane.state.pool, 301, "drawing 301 rows grows the pool to exactly 301")
    end)
end

return tests
