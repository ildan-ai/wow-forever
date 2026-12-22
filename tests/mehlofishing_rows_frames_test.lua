local ns = ...

-- Rows.Build: the widgets of the pole row and the lure row. The frame itself is
-- a fake that records what Build anchors into it; the two secure buttons are
-- fakes carrying the same recording methods so reparent, styling and hiding
-- can be checked. Build is the only step tested here: painting comes later.

-- Load Data, Pick and Rows into a fresh namespace, the shape the other Rows
-- tests use, so the module is exercised without the shared runner namespace.
local fish = {}
local dataChunk = loadfile("MehloFishing/Data.lua")
assert(dataChunk, "cannot load MehloFishing/Data.lua")
dataChunk("MehloFishing", fish)
assert(type(fish.Data) == "table", "Data.lua did not define ns.Data")

local pickChunk = loadfile("MehloFishing/Pick.lua")
assert(pickChunk, "cannot load MehloFishing/Pick.lua")
pickChunk("MehloFishing", fish)
assert(type(fish.Pick) == "table", "Pick.lua did not define ns.Pick")

local rowsChunk = loadfile("MehloFishing/Rows.lua")
assert(rowsChunk, "cannot load MehloFishing/Rows.lua")
rowsChunk("MehloFishing", fish)
assert(type(fish.Rows) == "table", "Rows.lua did not define ns.Rows")

local Rows = fish.Rows

-- Save and restore _G.CreateFrame around every test that stubs one: the runner
-- stubs it too, and Build's picker branch picks up whatever global is set.
local savedCreateFrame = _G.CreateFrame
local function restoreCreateFrame()
    _G.CreateFrame = savedCreateFrame
end

-- A recording fake widget. Fields the tests read: points (list of recorded
-- SetPoint calls), width, height, size, wordWrap, text, colorTexture, shown,
-- parent, scripts and children. Every field is set only through a real
-- method, so the catch-all __index never hides a missing call: if Build never
-- called SetWidth, width stays nil and rawget reports it.
local function newWidget(kind)
    local w = {
        kind = kind,
        points = {},
        width = nil,
        height = nil,
        size = nil,
        wordWrap = nil,
        text = nil,
        colorTexture = nil,
        shown = nil,
        parent = nil,
        scripts = {},
        children = {},
        registeredClicks = nil,
    }
    setmetatable(w, {
        __index = function(_, key)
            if type(key) == "string" and key:match("^%u") then
                return function() end
            end
        end,
    })
    function w:SetPoint(point, rel, relPoint, x, y)
        self.points[#self.points + 1] = { point = point, rel = rel, relPoint = relPoint, x = x, y = y }
    end
    function w:SetSize(width, height)
        self.size = { width, height }
    end
    function w:SetWidth(width)
        self.width = width
    end
    function w:SetHeight(height)
        self.height = height
    end
    function w:SetWordWrap(flag)
        self.wordWrap = flag
    end
    function w:SetText(text)
        self.text = text
    end
    function w:SetTextColor(r, g, b)
        self.textColor = { r, g, b }
    end
    function w:SetColorTexture(r, g, b, a)
        self.colorTexture = { r, g, b, a }
    end
    function w:SetAllPoints(other)
        self.allPoints = other
    end
    function w:SetParent(parent)
        self.parent = parent
    end
    function w:Show()
        self.shown = true
    end
    function w:Hide()
        self.shown = false
    end
    function w:SetJustifyH(justify)
        self.justifyH = justify
    end
    function w:SetTexture(texture)
        self.texture = texture
    end
    function w:SetDesaturated(flag)
        self.desaturated = flag
    end
    function w:RegisterForClicks(...)
        self.registeredClicks = { ... }
    end
    function w:SetScript(name, handler)
        self.scripts[name] = handler
    end
    function w:CreateTexture(...)
        local t = newWidget("Texture")
        self.children[#self.children + 1] = t
        return t
    end
    function w:CreateFontString(...)
        local f = newWidget("FontString")
        self.children[#self.children + 1] = f
        return f
    end
    return w
end

-- Build a fresh fake world for one call: the frame every widget anchors to,
-- the two secure buttons ns.Core carries, and the picker stub. Rows.w is reset
-- first so each test builds from scratch. Callers restore CreateFrame with
-- restoreCreateFrame when the test finishes. Returns frame, equip, apply.
local function makeWorld()
    Rows.w = nil
    _G.CreateFrame = function() return newWidget("Button") end
    local frame = newWidget("Frame")
    local equip = newWidget("Button")
    local apply = newWidget("Button")
    fish.Core = { equipButton = equip, lureButton = apply }
    return frame, equip, apply
end

return {
    -- Build anchors the nine row widgets at the stated points. The offsets
    -- count down from the frame top and the recorded y is negative, so a row
    -- at "y 106" reads y = -106 in the recorded point.
    build_places_the_nine_row_widgets = function(_, assert_eq)
        local frame = makeWorld()
        local w = Rows.Build(frame)
        assert_eq(type(w), "table")

        -- The pole icon: 30x30 at TOPLEFT x16 y104.
        assert_eq(#w.poleIcon.points, 1)
        assert_eq(w.poleIcon.points[1].point, "TOPLEFT")
        assert_eq(w.poleIcon.points[1].rel, frame)
        assert_eq(w.poleIcon.points[1].relPoint, "TOPLEFT")
        assert_eq(w.poleIcon.points[1].x, 16)
        assert_eq(w.poleIcon.points[1].y, -104)
        assert_eq(w.poleIcon.size[1], 30)
        assert_eq(w.poleIcon.size[2], 30)

        -- The pole name: left column, one line, left justified.
        assert_eq(#w.poleName.points, 1)
        assert_eq(w.poleName.points[1].point, "TOPLEFT")
        assert_eq(w.poleName.points[1].relPoint, "TOPLEFT")
        assert_eq(w.poleName.points[1].x, 54)
        assert_eq(w.poleName.points[1].y, -106)
        assert_eq(w.poleName.width, 200)
        assert_eq(w.poleName.wordWrap, false)
        assert_eq(w.poleName.justifyH, "LEFT")

        -- The pole bonus hangs from the right edge.
        assert_eq(#w.poleBonus.points, 1)
        assert_eq(w.poleBonus.points[1].point, "TOPRIGHT")
        assert_eq(w.poleBonus.points[1].relPoint, "TOPRIGHT")
        assert_eq(w.poleBonus.points[1].x, -16)
        assert_eq(w.poleBonus.points[1].y, -106)
        assert_eq(w.poleBonus.justifyH, "RIGHT")

        -- The pole note sits one row below the name, grey and one line.
        assert_eq(#w.poleNote.points, 1)
        assert_eq(w.poleNote.points[1].point, "TOPLEFT")
        assert_eq(w.poleNote.points[1].relPoint, "TOPLEFT")
        assert_eq(w.poleNote.points[1].x, 54)
        assert_eq(w.poleNote.points[1].y, -122)
        assert_eq(w.poleNote.width, 200)
        assert_eq(w.poleNote.wordWrap, false)
        assert_eq(w.poleNote.textColor[1], 0.6)
        assert_eq(w.poleNote.textColor[2], 0.6)
        assert_eq(w.poleNote.textColor[3], 0.6)

        -- The lure socket: dark, 30x30, at the left column.
        assert_eq(#w.lureSocket.points, 1)
        assert_eq(w.lureSocket.points[1].point, "TOPLEFT")
        assert_eq(w.lureSocket.points[1].relPoint, "TOPLEFT")
        assert_eq(w.lureSocket.points[1].x, 16)
        assert_eq(w.lureSocket.points[1].y, -140)
        assert_eq(w.lureSocket.size[1], 30)
        assert_eq(w.lureSocket.size[2], 30)
        assert_eq(w.lureSocket.colorTexture[1], 0.08)
        assert_eq(w.lureSocket.colorTexture[2], 0.08)
        assert_eq(w.lureSocket.colorTexture[3], 0.08)
        assert_eq(w.lureSocket.colorTexture[4], 1)

        -- The lure icon draws over the socket in the same place.
        assert_eq(#w.lureIcon.points, 1)
        assert_eq(w.lureIcon.points[1].point, "TOPLEFT")
        assert_eq(w.lureIcon.points[1].rel, frame)
        assert_eq(w.lureIcon.points[1].x, 16)
        assert_eq(w.lureIcon.points[1].y, -140)
        assert_eq(w.lureIcon.size[1], 30)
        assert_eq(w.lureIcon.size[2], 30)

        -- The lure name: left column, one line, below the socket row.
        assert_eq(#w.lureName.points, 1)
        assert_eq(w.lureName.points[1].point, "TOPLEFT")
        assert_eq(w.lureName.points[1].relPoint, "TOPLEFT")
        assert_eq(w.lureName.points[1].x, 54)
        assert_eq(w.lureName.points[1].y, -142)
        assert_eq(w.lureName.width, 200)
        assert_eq(w.lureName.wordWrap, false)

        -- The lure bonus hangs from the right edge beside the name.
        assert_eq(#w.lureBonus.points, 1)
        assert_eq(w.lureBonus.points[1].point, "TOPRIGHT")
        assert_eq(w.lureBonus.points[1].relPoint, "TOPRIGHT")
        assert_eq(w.lureBonus.points[1].x, -16)
        assert_eq(w.lureBonus.points[1].y, -142)
        assert_eq(w.lureBonus.justifyH, "RIGHT")

        -- The lure note: the widest row, grey and one line.
        assert_eq(#w.lureNote.points, 1)
        assert_eq(w.lureNote.points[1].point, "TOPLEFT")
        assert_eq(w.lureNote.points[1].relPoint, "TOPLEFT")
        assert_eq(w.lureNote.points[1].x, 54)
        assert_eq(w.lureNote.points[1].y, -158)
        assert_eq(w.lureNote.width, 280)
        assert_eq(w.lureNote.wordWrap, false)
        assert_eq(w.lureNote.textColor[1], 0.6)
        restoreCreateFrame()
    end,

    -- Build reparents the two secure buttons into the frame, sizes them,
    -- anchors them off the right edge, gives each the dark red backing and
    -- its label, and hides both until Refresh decides to show one.
    build_reparents_and_styles_the_secure_buttons = function(_, assert_eq)
        local frame, equip, apply = makeWorld()
        local w = Rows.Build(frame)

        -- Both buttons moved onto the frame and are hidden.
        assert_eq(w.equipButton, equip)
        assert_eq(w.applyButton, apply)
        assert_eq(equip.parent, frame)
        assert_eq(apply.parent, frame)
        assert_eq(equip.shown, false)
        assert_eq(apply.shown, false)

        -- Sizes: equip is the short row, apply the taller one.
        assert_eq(equip.size[1], 60)
        assert_eq(equip.size[2], 18)
        assert_eq(apply.size[1], 60)
        assert_eq(apply.size[2], 20)

        -- Anchors: both off the right edge, equip higher than apply.
        assert_eq(#equip.points, 1)
        assert_eq(equip.points[1].point, "TOPRIGHT")
        assert_eq(equip.points[1].rel, frame)
        assert_eq(equip.points[1].relPoint, "TOPRIGHT")
        assert_eq(equip.points[1].x, -16)
        assert_eq(equip.points[1].y, -120)
        assert_eq(#apply.points, 1)
        assert_eq(apply.points[1].point, "TOPRIGHT")
        assert_eq(apply.points[1].rel, frame)
        assert_eq(apply.points[1].relPoint, "TOPRIGHT")
        assert_eq(apply.points[1].x, -16)
        assert_eq(apply.points[1].y, -146)

        -- Backings: dark red, filling the whole button.
        assert_eq(equip.bg.colorTexture[1], 0.48)
        assert_eq(equip.bg.colorTexture[2], 0.06)
        assert_eq(equip.bg.colorTexture[3], 0.06)
        assert_eq(equip.bg.allPoints, equip)
        assert_eq(apply.bg.colorTexture[1], 0.48)
        assert_eq(apply.bg.colorTexture[2], 0.06)
        assert_eq(apply.bg.colorTexture[3], 0.06)
        assert_eq(apply.bg.allPoints, apply)

        -- Labels.
        assert_eq(equip.text.text, "Equip")
        assert_eq(apply.text.text, "Apply")
        restoreCreateFrame()
    end,

    -- Build is idempotent: the second call returns the same table and
    -- anchors nothing new, and the styling of the buttons is not rebuilt.
    build_is_idempotent = function(_, assert_eq)
        local frame, equip = makeWorld()
        local first = Rows.Build(frame)
        local childCount = #frame.children
        local pointsBefore = #equip.points
        local bgText = equip.text

        local second = Rows.Build(frame)
        assert_eq(second, first)
        assert_eq(#frame.children, childCount)
        assert_eq(#equip.points, pointsBefore)
        assert_eq(equip.text, bgText)
        restoreCreateFrame()
    end,

    -- Build works with no ns.Core at all: the buttons stay nil and nothing
    -- touches a missing secure frame.
    build_without_core_leaves_buttons_nil = function(_, assert_eq)
        Rows.w = nil
        fish.Core = nil
        _G.CreateFrame = function() return newWidget("Button") end
        local frame = newWidget("Frame")
        local w = Rows.Build(frame)
        assert_eq(type(w), "table")
        assert_eq(w.equipButton, nil)
        assert_eq(w.applyButton, nil)
        restoreCreateFrame()
    end,

    -- The picker is hidden with a fixed name width and no wrap, so a long
    -- name is cut with an ellipsis. Its click runs Rows.OnPickerClick as
    -- looked up at click time, so replacing the function changes what a
    -- click does.
    picker_is_hidden_and_clicks_run_the_hook = function(_, assert_eq)
        local frame, equip, apply = makeWorld()

        -- The picker needs a CreateFrame global; makeWorld() stubs it, and
        -- the stub is restored below so it never leaks.
        local picker
        local ok, err = pcall(function()
            _G.CreateFrame = function(kind, name, parent)
                picker = newWidget(kind)
                picker.nameField = name
                picker.parentField = parent
                return picker
            end

            local w = Rows.Build(frame)
            assert_eq(type(w.picker), "table")
            assert_eq(w.picker.parentField, frame)
            assert_eq(w.picker.size[1], 180)
            assert_eq(w.picker.size[2], 18)
            assert_eq(#w.picker.points, 1)
            assert_eq(w.picker.points[1].point, "TOPLEFT")
            assert_eq(w.picker.points[1].rel, frame)
            assert_eq(w.picker.points[1].relPoint, "TOPLEFT")
            assert_eq(w.picker.points[1].x, 54)
            assert_eq(w.picker.points[1].y, -140)
            assert_eq(w.picker.shown, false)
            assert_eq(w.picker.registeredClicks[1], "LeftUp")

            -- The name child: fixed width, one line.
            assert_eq(w.picker.name.width, 150)
            assert_eq(w.picker.name.wordWrap, false)

            -- The arrow child carries the "v" marker.
            assert_eq(w.picker.arrow.text, "v")

            -- A click runs Rows.OnPickerClick as it stands at click time.
            local ran = 0
            local original = Rows.OnPickerClick
            Rows.OnPickerClick = function()
                ran = ran + 1
            end
            w.picker.scripts.OnClick()
            assert_eq(ran, 1)
            Rows.OnPickerClick = function()
                ran = ran + 100
            end
            w.picker.scripts.OnClick()
            assert_eq(ran, 101)
            Rows.OnPickerClick = original
        end)
        restoreCreateFrame()
        if not ok then
            error(err)
        end
    end,

    -- Build(nil) answers nil and leaves Rows.w nil, so a later call with a
    -- real frame still builds.
    build_nil_frame_returns_nil = function(_, assert_eq)
        Rows.w = nil
        local w = Rows.Build(nil)
        assert_eq(w, nil)
        assert_eq(Rows.w, nil)
    end,
}