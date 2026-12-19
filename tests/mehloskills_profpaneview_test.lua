local ns = ...

-- ProfPaneView over the fake client: the title block, the divider, the
-- line layout with gaps and wrapping, the pool reuse, the tooltip wiring
-- and the safe Hide path. The module does not exist yet, so every test
-- fails until MehloSkills/ProfPaneView.lua lands.
-- A fresh module per test, matching tests/mehloskills_stock_test.lua:
-- a clean ns2 per loadfile so no module state leaks between tests.
local function loadView()
    local ns2 = {}
    local chunk = loadfile("MehloSkills/ProfPaneView.lua")
    assert(chunk, "cannot load MehloSkills/ProfPaneView.lua")
    chunk("MehloSkills", ns2)
    local View = ns2.ProfPaneView
    assert(type(View) == "table", "ProfPaneView.lua did not define ns.ProfPaneView")
    return ns2, View
end

-- A recording fake frame: every method a real client frame has, storing what it was told.
local function newFrame(kind)
    local f = { kind = kind, points = {}, scripts = {} }
    function f:SetText(text) f.text = text end
    -- 14 per line: one line plus one extra per newline in the text.
    function f:GetStringHeight()
        local _, n = string.gsub(f.text or "", "\n", "")
        return 14 * (1 + n)
    end
    function f:GetStringWidth() return 6 * #(f.text or "") end    function f:SetPoint(point, rel, relPoint, x, y)
        f.points[#f.points + 1] = { point = point, rel = rel, relPoint = relPoint, x = x, y = y }
    end
    function f:ClearAllPoints() f.points = {} end
    function f:SetHeight(h) f.height = h end function f:SetWidth(w) f.w = w end
    function f:SetSize(w, h) f.w = w; f.h = h end
    function f:Show() f.shown = true end function f:Hide() f.shown = false end
    function f:SetScript(name, fn) f.scripts[name] = fn end
    function f:EnableMouse(flag) f.mouse = flag end
    function f:SetTexture(tex) f.texture = tex end
    function f:SetJustifyH(j) f.justifyH = j end
    function f:SetWordWrap(w) f.wrap = w end function f:SetFontObject(o) f.fontObject = o end
    function f:CreateTexture() return newFrame("Texture") end
    function f:CreateFontString() return newFrame("FontString") end
    return f
end

-- A recording fake tooltip: calls land in .calls rows as { op, a, b }.
local function newTooltip()
    local tt = { calls = {} }
    local function rec(op, a, b) tt.calls[#tt.calls + 1] = { op = op, a = a, b = b } end
    function tt:SetOwner(owner, anchor) rec("SetOwner", owner, anchor) end
    function tt:SetHyperlink(link) rec("SetHyperlink", link) end
    function tt:Show() rec("Show") end function tt:Hide() rec("Hide") end
    return tt
end

-- Installs the fake client for one test and restores the globals after, so no fakes leak.
local function withClient(fn)
    local oldCreate, oldTooltip = _G.CreateFrame, _G.GameTooltip
    _G.CreateFrame = function(kind) return newFrame(kind) end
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
-- A host with fresh state and fake frames; iconHit only when asked, since it may be nil.
local function newHost(withHit)
    local host = { child = newFrame("Frame"), state = {}, iconHit = nil, icon = newFrame("Texture"),
        name = newFrame("FontString"), sub = newFrame("FontString"), divider = newFrame("Texture") }
    if withHit then host.iconHit = newFrame("Button") end
    return host
end

local tests = {}

function tests.draw_title_block(_, assert_eq)
    withClient(function()
        local _, View = loadView()
        local host = newHost(true)
        local model = { name = "Alchemy", icon = 2841, itemID = 2841, sub = "Mix stuff",
            lines = { { kind = "heading", left = "Flasks", gap = true },
                { kind = "material", left = "Goldclover", right = "x2", icon = 2841, itemID = 2841, gap = true },
                { kind = "row", left = "Total", right = "3", gap = true } } }
        local height = View.Draw(host, model, 240)
        assert_eq(host.icon.texture, 2841, "the icon texture is the model icon")
        assert_eq(host.icon.w, 40, "the icon width is 40")
        assert_eq(host.icon.h, 40, "the icon height is 40")
        local p = lastPoint(host.icon, "TOPLEFT")
        assert_eq(p and p.rel == host.child and p.relPoint == "TOPLEFT" and p.x == 4 and p.y == -4, true,
            "the icon sits at TOPLEFT 4,-4 of the child")
        assert_eq(host.icon.shown, true, "the icon is shown")
        assert_eq(host.name.text, "Alchemy", "the name text is the model name")
        p = lastPoint(host.name, "TOPLEFT")
        assert_eq(p and p.rel == host.child and p.x == 50 and p.y == -4, true, "the name starts at 50 under the icon")
        p = lastPoint(host.name, "RIGHT")
        assert_eq(p and p.rel == host.child and p.relPoint == "RIGHT" and p.x == -4 and p.y == 0, true,
            "the name is clamped to the right edge")
        assert_eq(host.sub.text, "Mix stuff", "the sub text is the model sub")
        assert_eq(host.sub.w, 240 - 50 - 4, "the sub width leaves room for the icon")
        p = lastPoint(host.sub, "TOPLEFT")
        assert_eq(p and p.rel == host.name and p.relPoint == "BOTTOMLEFT" and p.x == 0 and p.y == -2, true,
            "the sub hangs under the name")
        -- 4 + 14 + 2 + 14 + 4 is 38, so the 48 floor wins for the title.
        p = lastPoint(host.divider, "TOPLEFT")
        assert_eq(p and p.rel == host.child and p.x == 4 and p.y == -48, true, "the divider left sits under the title")
        p = lastPoint(host.divider, "TOPRIGHT")
        assert_eq(p and p.rel == host.child and p.relPoint == "TOPRIGHT" and p.x == -4 and p.y == -48, true,
            "the divider right sits under the title")
        assert_eq(host.divider.shown, true, "the divider is shown")
        assert_eq(host.iconHit.itemID, 2841, "the hit button keeps the item id")
        assert_eq(host.iconHit.w, 40, "the hit button is 40 wide")
        assert_eq(host.iconHit.mouse, true, "the hit button takes the mouse for the tooltip")
        -- Hand arithmetic: y starts at -58, the heading costs 16, the
        -- material with a right text costs 18, the row costs 16, so
        -- -58 - 16 - 18 - 16 is -124 and the return is 124 + 8.
        assert_eq(type(height) == "number", true, "Draw returns a number height")
        assert_eq(height, 132, "the returned height matches the hand arithmetic")
        assert_eq(lastPoint(host.state.pool[1], "TOPLEFT").y, -58, "the heading frame y")
        assert_eq(host.state.pool[2].height, 18, "the material line is 18 tall")
        assert_eq(lastPoint(host.state.pool[3], "TOPLEFT").y, -108, "the row frame y")
    end)
end

function tests.draw_without_icon(_, assert_eq)
    withClient(function()
        local _, View = loadView()
        local host = newHost(false)
        View.Draw(host, { name = "Cooking", sub = "Food", lines = {} }, 240)
        assert_eq(host.icon.shown, false, "the icon is hidden without an icon")
        local p = lastPoint(host.name, "TOPLEFT")
        assert_eq(p and p.x == 4, true, "the name starts at 4 without an icon")
        assert_eq(host.sub.w, 240 - 4 - 4, "the sub uses the width minus margins")
    end)
end

function tests.line_positions(_, assert_eq)
    withClient(function()
        local _, View = loadView()
        local host = newHost(false)
        local model = { name = "Sk", sub = "", lines = {
            -- The first line ignores its gap, whatever it says.
            { kind = "heading", left = "Ore", gap = true },
            { kind = "material", left = "Copper Ore", right = "20", icon = 2841, gap = true },
            { kind = "holder", left = "Bags", gap = true },
            { kind = "holder", left = "Bank", gap = true },
            { kind = "note", left = "Smelt it", gap = true } } }
        local height = View.Draw(host, model, 240)
        -- Hand arithmetic: y starts at -58; each gap costs 10 for a
        -- heading and 8 otherwise, the material is 18 tall, the rest 16.
        assert_eq(lastPoint(host.state.pool[1], "TOPLEFT").y, -58, "the heading y ignores the first gap")
        assert_eq(host.state.pool[1].height, 16, "the heading height is 16")
        assert_eq(lastPoint(host.state.pool[2], "TOPLEFT").y, -82, "the material y after the 8 gap")
        assert_eq(host.state.pool[2].height, 18, "the material height is 18")
        assert_eq(lastPoint(host.state.pool[3], "TOPLEFT").y, -108, "the first holder y")
        assert_eq(lastPoint(host.state.pool[4], "TOPLEFT").y, -132, "the second holder y")
        assert_eq(lastPoint(host.state.pool[5], "TOPLEFT").y, -156, "the note y")
        assert_eq(host.state.pool[5].height, 16, "the note height floors at 16")
        -- -58 - 16 - 8 - 18 - 8 - 16 - 8 - 16 - 8 - 16 is -172, so 180.
        assert_eq(height, 180, "the returned height matches the running total")
        local icon = host.state.pool[2].iconTex
        assert_eq(icon.texture, 2841, "the material icon texture is set")
        assert_eq(icon.shown, true, "the material icon is shown")
        local ip = lastPoint(icon, "TOPLEFT")
        assert_eq(ip and ip.rel == host.state.pool[2] and ip.x == 4 and ip.y == 0, true,
            "the material icon sits at the top of its line")
        assert_eq(host.state.pool[1].iconTex.shown, false, "a heading hides the icon")
        assert_eq(host.state.pool[5].iconTex.shown, false, "a note hides the icon")
    end)
end

function tests.right_wraps_when_narrow(_, assert_eq)
    withClient(function()
        local _, View = loadView()
        local left, right = string.rep("a", 30), string.rep("b", 30)
        -- 30 chars measure 180 each, 180 + 180 + 8 is 368, and 368 beats
        -- 240 - 4 - 4, so the right text drops to a second line.
        local host = newHost(false)
        local model = { name = "n", sub = "", lines = { { kind = "row", left = left, right = right } } }
        View.Draw(host, model, 240)
        local frame = host.state.pool[1]
        local p = lastPoint(frame.right, "TOPRIGHT")
        assert_eq(p and p.y == -16, true, "the wrapped right text sits 16 low")
        assert_eq(frame.height, 32, "the wrapped line is 32 tall")
        -- The very same line at 600 fits: 368 stays under 592.
        local wide = newHost(false)
        View.Draw(wide, model, 600)
        p = lastPoint(wide.state.pool[1].right, "TOPRIGHT")
        assert_eq(p and p.y == 0, true, "the fitting right text stays on the line")
        assert_eq(wide.state.pool[1].height, 16, "the fitting line is 16 tall")
    end)
end

function tests.note_wraps_and_measures(_, assert_eq)
    withClient(function()
        local _, View = loadView()
        local host = newHost(false)
        local model = { name = "n", sub = "", lines = { { kind = "note", left = "one\ntwo\nthree" } } }
        View.Draw(host, model, 240)
        local frame = host.state.pool[1]
        -- Two newlines make three lines of 14, so 42 beats the 16 floor.
        assert_eq(frame.height, 42, "the note measures its wrapped lines")
        assert_eq(frame.left.wrap, true, "the note wraps its text")
        assert_eq(frame.left.w, 240 - 22 - 4, "the note width leaves the indent and margin")
    end)
end

function tests.pool_reuse_hides_extras(_, assert_eq)
    withClient(function()
        local _, View = loadView()
        local host = newHost(false)
        local five = { name = "n", sub = "", lines = { { kind = "row", left = "1" },
            { kind = "row", left = "2" }, { kind = "row", left = "3" },
            { kind = "row", left = "4" }, { kind = "row", left = "5" } } }
        View.Draw(host, five, 240)
        local first, second = host.state.pool[1], host.state.pool[2]
        assert_eq(#host.state.pool, 5, "the pool grew to five frames")
        local two = { name = "n", sub = "", lines = { { kind = "row", left = "1" }, { kind = "row", left = "2" } } }
        View.Draw(host, two, 240)
        -- The first two lines reuse the very same frame tables.
        assert_eq(host.state.pool[1] == first, true, "the first frame is reused")
        assert_eq(host.state.pool[2] == second, true, "the second frame is reused")
        assert_eq(#host.state.pool, 5, "the pool keeps its extra frames")
        -- The frames past the drawn lines are hidden and unarmed.
        for i = 3, 5 do
            assert_eq(host.state.pool[i].shown, false, "extra frame " .. i .. " is hidden")
            assert_eq(host.state.pool[i].itemID == nil, true, "extra frame " .. i .. " has no item")
        end
        assert_eq(host.state.pool[1].shown, true, "a reused frame is shown again")
    end)
end

function tests.tooltip_wiring(_, assert_eq)
    withClient(function(tt)
        local _, View = loadView()
        local host = newHost(false)
        local model = { name = "n", sub = "", lines = {
            { kind = "material", left = "Herb", itemID = 2841 },
            { kind = "row", left = "Plain" } } }
        View.Draw(host, model, 240)
        local armed, plain = host.state.pool[1], host.state.pool[2]
        armed.scripts.OnEnter(armed)
        assert_eq(#tt.calls, 3, "OnEnter makes the three tooltip calls")
        assert_eq(tt.calls[1].op == "SetOwner" and tt.calls[1].a == armed and tt.calls[1].b == "ANCHOR_RIGHT", true,
            "the tooltip is owned by the frame at ANCHOR_RIGHT")
        assert_eq(tt.calls[2].op == "SetHyperlink" and tt.calls[2].a == "item:2841", true,
            "the tooltip links to item 2841")
        assert_eq(tt.calls[3].op, "Show", "the tooltip is shown")
        armed.scripts.OnLeave(armed)
        assert_eq(tt.calls[4].op, "Hide", "OnLeave hides the tooltip")
        -- The unarmed frame does nothing on enter, but still hides on leave.
        plain.scripts.OnEnter(plain)
        assert_eq(#tt.calls, 4, "OnEnter without an item id does nothing")
        plain.scripts.OnLeave(plain)
        assert_eq(tt.calls[5].op, "Hide", "OnLeave without an item id still hides")
    end)
end

function tests.icon_hit_gets_item(_, assert_eq)
    withClient(function()
        local _, View = loadView()
        local host = newHost(true)
        View.Draw(host, { name = "n", sub = "", icon = 2841, itemID = 2841, lines = {} }, 240)
        assert_eq(host.iconHit.itemID, 2841, "the hit button carries the item id")
        assert_eq(host.iconHit.mouse, true, "the hit button takes the mouse")
        assert_eq(host.iconHit.shown, true, "the hit button is shown")
        -- Without an item the button must not grab the mouse.
        local bare = newHost(true)
        View.Draw(bare, { name = "n", sub = "", lines = {} }, 240)
        assert_eq(bare.iconHit.itemID == nil, true, "the bare hit button has no item")
        assert_eq(bare.iconHit.mouse, false, "the bare hit button releases the mouse")
    end)
end

function tests.hide_everything(_, assert_eq)
    withClient(function()
        local _, View = loadView()
        local host = newHost(true)
        local model = { name = "n", sub = "", lines = { { kind = "row", left = "1" }, { kind = "row", left = "2" } } }
        View.Draw(host, model, 240)
        View.Hide(host)
        assert_eq(host.state.pool[1].shown, false, "Hide hides the first pooled frame")
        assert_eq(host.state.pool[2].shown, false, "Hide hides the second pooled frame")
        assert_eq(host.iconHit.shown, false, "Hide hides the hit button")
        -- Hide must not throw on junk input, whatever the caller kept.
        View.Hide(nil)
        View.Hide({})
    end)
end

function tests.no_client_no_throw(_, assert_eq)
    local _, View = loadView()
    local model = { name = "n", sub = "s", lines = { { kind = "row", left = "x" } } }
    local oldCreate = _G.CreateFrame
    _G.CreateFrame = nil
    -- pcall only so the global is restored even if an assert fires.
    local ok, err = pcall(function()
        local host = newHost(false)
        assert_eq(View.Draw(host, model, 240) == nil, true, "Draw without CreateFrame returns nil")
        assert_eq(View.Draw(nil, model, 240) == nil, true, "Draw with a nil host returns nil")
        assert_eq(View.Draw(host, nil, 240) == nil, true, "Draw with a nil model returns nil")
    end)
    _G.CreateFrame = oldCreate
    assert_eq(ok, true, "no client Draw calls throw: " .. tostring(err))
end

function tests.bad_width_defaults(_, assert_eq)
    withClient(function()
        local _, View = loadView()
        -- A nil width behaves like 240: the sub gets 240 - 4 - 4.
        local host = newHost(false)
        View.Draw(host, { name = "n", sub = "s", lines = {} }, nil)
        assert_eq(host.sub.w, 240 - 4 - 4, "a nil width counts as 240")
        -- A junk width behaves like 240: the long row still wraps to 32.
        local junk = newHost(false)
        View.Draw(junk, { name = "n", sub = "", lines = {
            { kind = "row", left = string.rep("a", 30), right = string.rep("b", 30) } } }, "x")
        assert_eq(junk.state.pool[1].height, 32, "a junk width wraps like 240")
    end)
end

return tests
