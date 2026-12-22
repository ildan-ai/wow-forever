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

-- Save and restore _G.InCombatLockdown for the combat guard tests.
local savedInCombatLockdown = _G.InCombatLockdown
local function restoreInCombatLockdown()
    _G.InCombatLockdown = savedInCombatLockdown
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
        -- The client rejects a click name it does not know, so the fake must too.
        for _, click in ipairs({ ... }) do
            local button = click:match("^(%a+)Up$") or click:match("^(%a+)Down$")
            local known = button == "Any" or button == "LeftButton" or button == "RightButton" or button == "MiddleButton"
            assert(known, "bad argument to RegisterForClicks: " .. click)
        end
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
    Rows.frame = nil
    Rows.carried = nil
    Rows.list = nil
    Rows.listRows = {}
    Rows.listOpen = false
    _G.CreateFrame = function() return newWidget("Button") end
    local frame = newWidget("Frame")
    local equip = newWidget("Button")
    local apply = newWidget("Button")
    fish.Core = { equipButton = equip, lureButton = apply }
    return frame, equip, apply
end

-- Shared fake env for the picker tests: Fishing Pole 6256 worn, the two real
-- lures carry icons and names, and no enchant is active.
local function picker_env()
    return {
        itemName = function(id)
            if id == 6256 then return "Fishing Pole" end
            if id == 6532 then return "Bright Baubles" end
            if id == 6533 then return "Aquadynamic Fish Attractor" end
            if id == 6530 then return "Native Fishing Frenzy" end
            return nil
        end,
        itemIcon = function(id)
            if id == 6256 then return 135874 end
            if id == 6532 then return 135875 end
            if id == 6533 then return 135876 end
            if id == 6530 then return 135877 end
            return nil
        end,
        lureInfo = function()
            return nil, nil
        end,
    }
end

return {
    -- Build anchors the nine row widgets at the stated points. The offsets
    -- count down from the frame top and the recorded y is negative, so a row
    -- at "y 106" reads y = -106 in the recorded point.
    build_places_the_nine_row_widgets = function(_, assert_eq)
        local frame = makeWorld()
        local w = Rows.Build(frame)
        assert_eq(type(w), "table")

        -- The pole icon: 30x30 at TOPLEFT x54 y99.
        assert_eq(#w.poleIcon.points, 1)
        assert_eq(w.poleIcon.points[1].point, "TOPLEFT")
        assert_eq(w.poleIcon.points[1].rel, frame)
        assert_eq(w.poleIcon.points[1].relPoint, "TOPLEFT")
        assert_eq(w.poleIcon.points[1].x, 54)
        assert_eq(w.poleIcon.points[1].y, -99)
        assert_eq(w.poleIcon.size[1], 30)
        assert_eq(w.poleIcon.size[2], 30)

        -- The pole name: left column, one line, left justified.
        assert_eq(#w.poleName.points, 1)
        assert_eq(w.poleName.points[1].point, "TOPLEFT")
        assert_eq(w.poleName.points[1].relPoint, "TOPLEFT")
        assert_eq(w.poleName.points[1].x, 92)
        assert_eq(w.poleName.points[1].y, -101)
        assert_eq(w.poleName.width, 200)
        assert_eq(w.poleName.wordWrap, false)
        assert_eq(w.poleName.justifyH, "LEFT")

        -- The pole bonus hangs beside the name, left justified.
        assert_eq(#w.poleBonus.points, 1)
        assert_eq(w.poleBonus.points[1].point, "LEFT")
        assert_eq(w.poleBonus.points[1].rel, w.poleName)
        assert_eq(w.poleBonus.points[1].relPoint, "RIGHT")
        assert_eq(w.poleBonus.points[1].x, 4)
        assert_eq(w.poleBonus.points[1].y, 0)
        assert_eq(w.poleBonus.justifyH, "LEFT")

        -- The pole note sits one row below the name, grey and one line.
        assert_eq(#w.poleNote.points, 2)
        assert_eq(w.poleNote.points[1].point, "TOPLEFT")
        assert_eq(w.poleNote.points[1].relPoint, "TOPLEFT")
        assert_eq(w.poleNote.points[1].x, 92)
        assert_eq(w.poleNote.points[1].y, -120)
        assert_eq(w.poleNote.points[2].point, "TOPRIGHT")
        assert_eq(w.poleNote.points[2].x, -8)
        assert_eq(w.poleNote.points[2].y, -120)
        assert_eq(w.poleNote.wordWrap, false)
        assert_eq(w.poleNote.textColor[1], 0.6)
        assert_eq(w.poleNote.textColor[2], 0.6)
        assert_eq(w.poleNote.textColor[3], 0.6)

        -- The lure socket: dark, 30x30, at the left column.
        assert_eq(#w.lureSocket.points, 1)
        assert_eq(w.lureSocket.points[1].point, "TOPLEFT")
        assert_eq(w.lureSocket.points[1].relPoint, "TOPLEFT")
        assert_eq(w.lureSocket.points[1].x, 54)
        assert_eq(w.lureSocket.points[1].y, -138)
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
        assert_eq(w.lureIcon.points[1].x, 54)
        assert_eq(w.lureIcon.points[1].y, -138)
        assert_eq(w.lureIcon.size[1], 30)
        assert_eq(w.lureIcon.size[2], 30)

        -- The lure name: left column, one line, below the socket row.
        assert_eq(#w.lureName.points, 1)
        assert_eq(w.lureName.points[1].point, "TOPLEFT")
        assert_eq(w.lureName.points[1].relPoint, "TOPLEFT")
        assert_eq(w.lureName.points[1].x, 92)
        assert_eq(w.lureName.points[1].y, -141)
        assert_eq(w.lureName.width, 200)
        assert_eq(w.lureName.wordWrap, false)

        -- The lure bonus hangs beside the name, left justified.
        assert_eq(#w.lureBonus.points, 1)
        assert_eq(w.lureBonus.points[1].point, "LEFT")
        assert_eq(w.lureBonus.points[1].rel, w.lureName)
        assert_eq(w.lureBonus.points[1].relPoint, "RIGHT")
        assert_eq(w.lureBonus.points[1].x, 4)
        assert_eq(w.lureBonus.points[1].y, 0)
        assert_eq(w.lureBonus.justifyH, "LEFT")

        -- The lure note: the widest row, grey and one line.
        assert_eq(#w.lureNote.points, 2)
        assert_eq(w.lureNote.points[1].point, "TOPLEFT")
        assert_eq(w.lureNote.points[1].relPoint, "TOPLEFT")
        assert_eq(w.lureNote.points[1].x, 92)
        assert_eq(w.lureNote.points[1].y, -157)
        assert_eq(w.lureNote.points[2].point, "TOPRIGHT")
        assert_eq(w.lureNote.points[2].x, -8)
        assert_eq(w.lureNote.points[2].y, -157)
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

        -- Sizes: both buttons are the short row, the same height as equip.
        assert_eq(equip.size[1], 60)
        assert_eq(equip.size[2], 18)
        assert_eq(apply.size[1], 60)
        assert_eq(apply.size[2], 18)

        -- Anchors: both off the right edge, apply level with the picker so it
        -- does not cover the note under it.
        assert_eq(#equip.points, 1)
        assert_eq(equip.points[1].point, "TOPRIGHT")
        assert_eq(equip.points[1].rel, frame)
        assert_eq(equip.points[1].relPoint, "TOPRIGHT")
        assert_eq(equip.points[1].x, -16)
        assert_eq(equip.points[1].y, -99)
        assert_eq(#apply.points, 1)
        assert_eq(apply.points[1].point, "TOPRIGHT")
        assert_eq(apply.points[1].rel, frame)
        assert_eq(apply.points[1].relPoint, "TOPRIGHT")
        assert_eq(apply.points[1].x, -16)
        assert_eq(apply.points[1].y, -140)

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
            assert_eq(w.picker.size[2], 26)
            assert_eq(#w.picker.points, 2)
            assert_eq(w.picker.points[1].point, "TOPLEFT")
            assert_eq(w.picker.points[1].rel, frame)
            assert_eq(w.picker.points[1].relPoint, "TOPLEFT")
            assert_eq(w.picker.points[1].x, 92)
            assert_eq(w.picker.points[1].y, -136)
            assert_eq(w.picker.points[2].point, "TOPRIGHT")
            assert_eq(w.picker.points[2].x, -84)
            assert_eq(w.picker.points[2].y, -136)
            assert_eq(w.picker.shown, false)
            assert_eq(w.picker.registeredClicks[1], "LeftButtonUp")

            -- The name child: one line.
            assert_eq(w.picker.name.wordWrap, false)

            -- The arrow child carries the scroll-down glyph.
            assert_eq(w.picker.arrow.texture, "Interface\\Buttons\\UI-ScrollBar-ScrollDownButton-Up")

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

    -- Paint a model with pole worn and lure on (enchant 265, 9 minutes):
    -- poleName yellow, poleBonus "+0" grey, poleNote "Worn", poleIcon not
    -- desaturated. Lure: name "Bright Baubles" yellow, bonus "+75" green,
    -- note "On the pole, ~9 min left", socket hidden, icon visible and not
    -- desaturated, both buttons hidden.
    paint_worn_pole_with_lure_on = function(_, assert_eq)
        local frame = makeWorld()
        local w = Rows.Build(frame)

        local env = {
            itemName = function(id)
                if id == 6256 then return "Fishing Pole" end
                if id == 6532 then return "Bright Baubles" end
                return nil
            end,
            itemIcon = function(id)
                if id == 6256 then return 135874 end
                if id == 6532 then return 135875 end
                return nil
            end,
            lureInfo = function()
                return 265, 540000
            end,
        }
        local view = { poleWorn = true, poleID = 6256 }
        local model = Rows.Model(view, env, 9, false)

        Rows.Paint(model, false)

        -- Pole row: name, bonus, note, icon.
        assert_eq(w.poleName.text, "Fishing Pole")
        assert_eq(w.poleName.textColor[1], 1)
        assert_eq(w.poleName.textColor[2], 1)
        assert_eq(w.poleName.textColor[3], 1)
        assert_eq(w.poleBonus.text, "+0")
        assert_eq(w.poleBonus.textColor[1], 0.6)
        assert_eq(w.poleBonus.textColor[2], 0.6)
        assert_eq(w.poleBonus.textColor[3], 0.6)
        assert_eq(w.poleNote.text, "Worn")
        assert_eq(w.poleIcon.desaturated, false)
        assert_eq(w.poleIcon.shown, true)

        -- Lure row: name, bonus, note, socket, icon, buttons.
        assert_eq(w.lureName.text, "Bright Baubles")
        assert_eq(w.lureName.textColor[1], 1)
        assert_eq(w.lureName.textColor[2], 1)
        assert_eq(w.lureName.textColor[3], 1)
        assert_eq(w.lureBonus.text, "+75")
        assert_eq(w.lureBonus.textColor[1], 0.12)
        assert_eq(w.lureBonus.textColor[2], 1)
        assert_eq(w.lureBonus.textColor[3], 0)
        assert_eq(w.lureNote.text, "On the pole, ~9 min left")
        assert_eq(w.lureSocket.shown, false)
        assert_eq(w.lureIcon.shown, true)
        assert_eq(w.lureIcon.desaturated, false)

        -- Buttons both hidden.
        assert_eq(w.equipButton.shown, false)
        assert_eq(w.applyButton.shown, false)

        restoreCreateFrame()
    end,

    -- Paint a model with pole only in bags and a lure carried (state "pick"
    -- with poleWorn false): poleIcon desaturated, poleNote says the fish key
    -- equips it, equipButton shown with red bg, applyButton shown with grey
    -- bg (disabled), lureNote "Equip the pole first.".
    paint_bags_pole_with_lure_pick = function(_, assert_eq)
        local frame = makeWorld()
        local w = Rows.Build(frame)

        local env = {
            itemName = function(id)
                if id == 6256 then return "Fishing Pole" end
                if id == 6532 then return "Bright Baubles" end
                if id == 6533 then return "Aquadynamic Fish Attractor" end
                return nil
            end,
            itemIcon = function(id)
                if id == 6256 then return 135874 end
                if id == 6532 then return 135875 end
                if id == 6533 then return 135876 end
                return nil
            end,
            lureInfo = function()
                return nil, nil
            end,
        }
        local view = {
            poleWorn = false,
            poleID = 6256,
        }
        local carried = {
            { id = 6532, bonus = 75, count = 4, name = "Bright Baubles", icon = 135875 },
        }
        view.carried = carried
        view.picked = fish.Pick.Choose(carried, nil)
        local model = Rows.Model(view, env, nil, false)

        Rows.Paint(model, false)

        -- Pole: bags state.
        assert_eq(w.poleIcon.desaturated, true)
        assert_eq(w.poleIcon.shown, true)
        assert_eq(w.poleNote.text, "In your bags. The fish key also equips it.")

        -- Equip button shown with red bg.
        assert_eq(w.equipButton.shown, true)
        assert_eq(w.equipButton.bg.colorTexture[1], 0.48)
        assert_eq(w.equipButton.bg.colorTexture[2], 0.06)
        assert_eq(w.equipButton.bg.colorTexture[3], 0.06)

        -- Apply button shown with grey bg (disabled state).
        assert_eq(w.applyButton.shown, true)
        assert_eq(w.applyButton.bg.colorTexture[1], 0.25)
        assert_eq(w.applyButton.bg.colorTexture[2], 0.25)
        assert_eq(w.applyButton.bg.colorTexture[3], 0.25)

        -- Lure note: must equip first.
        assert_eq(w.lureNote.text, "Equip the pole first.")

        restoreCreateFrame()
    end,

    -- Paint the hidden-button models: out of combat the "enabled" buttons are
    -- live; in combat the "hidden" buttons keep their grey backing (0.25) even
    -- though the client will not hide or show them.
    paint_hidden_button_in_combat_is_grey = function(_, assert_eq)
        local frame, equip, apply = makeWorld()
        local w = Rows.Build(frame)

        -- Out of combat: both buttons enabled, the live red backing.
        local enabledModel = {
            pole = { state = "none", name = "No pole", note = "", equip = "enabled" },
            lure = { state = "none", name = "None on", note = "", apply = "enabled" },
        }
        Rows.Paint(enabledModel, false)

        assert_eq(w.equipButton.bg.colorTexture[1], 0.48)
        assert_eq(w.applyButton.bg.colorTexture[1], 0.48)

        -- In combat: both buttons hidden, the grey backing stays.
        local hiddenModel = {
            pole = { state = "none", name = "No pole", note = "", equip = "hidden" },
            lure = { state = "none", name = "None on", note = "", apply = "hidden" },
        }
        Rows.Paint(hiddenModel, true)

        assert_eq(equip.bg.colorTexture[1], 0.25)
        assert_eq(equip.bg.colorTexture[2], 0.25)
        assert_eq(equip.bg.colorTexture[3], 0.25)
        assert_eq(apply.bg.colorTexture[1], 0.25)
        assert_eq(apply.bg.colorTexture[2], 0.25)
        assert_eq(apply.bg.colorTexture[3], 0.25)

        restoreCreateFrame()
    end,

    -- Paint the bags-pole state in combat: both buttons given shown = nil
    -- beforehand, and after Paint they are still nil because Show/Hide are
    -- skipped in combat. Equip bg grey (disabled), poleNote "In your bags.
    -- In combat.", poleIcon desaturated, poleName grey.
    paint_bags_pole_in_combat = function(_, assert_eq)
        local frame = makeWorld()
        local w = Rows.Build(frame)

        local env = {
            itemName = function(id)
                if id == 6256 then return "Fishing Pole" end
                return nil
            end,
            itemIcon = function(id)
                if id == 6256 then return 135874 end
                return nil
            end,
            lureInfo = function()
                return nil, nil
            end,
        }
        local view = {
            poleWorn = false,
            poleID = 6256,
        }
        local model = Rows.Model(view, env, nil, true)

        -- Buttons set to nil shown before Paint.
        w.equipButton.shown = nil
        w.applyButton.shown = nil

        Rows.Paint(model, true)

        -- Buttons still nil (no Show or Hide call in combat).
        assert_eq(w.equipButton.shown, nil)
        assert_eq(w.applyButton.shown, nil)

        -- Equip bg grey (disabled in combat).
        assert_eq(w.equipButton.bg.colorTexture[1], 0.25)
        assert_eq(w.equipButton.bg.colorTexture[2], 0.25)
        assert_eq(w.equipButton.bg.colorTexture[3], 0.25)

        -- Pole note and icon in combat.
        assert_eq(w.poleNote.text, "In your bags. In combat.")
        assert_eq(w.poleIcon.desaturated, true)

        -- Pole name grey in combat.
        assert_eq(w.poleName.textColor[1], 0.6)
        assert_eq(w.poleName.textColor[2], 0.6)
        assert_eq(w.poleName.textColor[3], 0.6)

        restoreCreateFrame()
    end,

    -- Paint nothing carried, pole worn, nothing on: lureSocket shown, lureIcon
    -- hidden, lureName "None on", lureNote "None in your bags", apply hidden.
    paint_worn_pole_nothing_on = function(_, assert_eq)
        local frame = makeWorld()
        local w = Rows.Build(frame)

        local env = {
            itemName = function(id)
                if id == 6256 then return "Fishing Pole" end
                return nil
            end,
            itemIcon = function(id)
                if id == 6256 then return 135874 end
                return nil
            end,
            lureInfo = function()
                return nil, nil
            end,
        }
        local view = { poleWorn = true, poleID = 6256 }
        local model = Rows.Model(view, env, nil, false)

        Rows.Paint(model, false)

        -- Lure row: none state.
        assert_eq(w.lureSocket.shown, true)
        assert_eq(w.lureIcon.shown, false)
        assert_eq(w.lureName.text, "None on")
        assert_eq(w.lureNote.text, "None in your bags")

        -- Apply button hidden.
        assert_eq(w.applyButton.shown, false)

        restoreCreateFrame()
    end,

    -- Paint no pole at all: poleName "No pole", poleIcon hidden, poleNote
    -- "None in your bags", poleBonus text "", equip hidden.
    paint_no_pole = function(_, assert_eq)
        local frame = makeWorld()
        local w = Rows.Build(frame)

        local env = {
            lureInfo = function()
                return nil, nil
            end,
        }
        local view = {}
        local model = Rows.Model(view, env, nil, false)

        Rows.Paint(model, false)

        -- Pole row: none state.
        assert_eq(w.poleName.text, "No pole")
        assert_eq(w.poleIcon.shown, false)
        assert_eq(w.poleNote.text, "None in your bags")
        assert_eq(w.poleBonus.text, "")

        -- Equip button hidden.
        assert_eq(w.equipButton.shown, false)

        restoreCreateFrame()
    end,

    -- S2: pole worn, nothing on, both lures carried. The picker fills the lure
    -- row with the strongest offer (Aquadynamic, +100 x3), the arrow shows
    -- because two kinds are carried, the icon is live (not desaturated) and
    -- the name yellow. The note tells the player to pick one and Apply, the
    -- Apply button is live with the dark red backing, the socket shows and
    -- the lure name is empty.
    paint_pick_state_with_both_lures_carried = function(_, assert_eq)
        local frame = makeWorld()
        local w = Rows.Build(frame)
        local env = picker_env()
        local view = { poleWorn = true, poleID = 6256 }
        local carried = fish.Pick.Carried({ [6533] = 3, [6532] = 4 }, env.itemName, env.itemIcon)
        view.carried = carried
        view.picked = fish.Pick.Choose(carried, nil)
        local model = Rows.Model(view, env, nil, false)

        Rows.Paint(model, false)

        -- Lure row in the pick state.
        assert_eq(w.lureName.text, "")
        assert_eq(w.lureSocket.shown, true)
        assert_eq(w.lureIcon.shown, false)
        assert_eq(w.lureNote.text, "None on. Pick one, then Apply.")

        -- The picker shows the strongest offer.
        assert_eq(w.picker.shown, true)
        assert_eq(w.picker.name.text, "Aquadynamic Fish Attractor")
        assert_eq(w.picker.bonus.text, "+100")
        assert_eq(w.picker.count.text, "x3")
        assert_eq(w.picker.bonus.textColor[1], 0.6)
        assert_eq(w.picker.bonus.textColor[2], 0.6)
        assert_eq(w.picker.bonus.textColor[3], 0.6)
        assert_eq(w.picker.arrow.shown, true)
        assert_eq(w.picker.icon.texture, 135876)
        assert_eq(w.picker.icon.desaturated, false)

        -- Apply is live with the dark red backing.
        assert_eq(w.applyButton.shown, true)
        assert_eq(w.applyButton.bg.colorTexture[1], 0.48)
        assert_eq(w.applyButton.bg.colorTexture[2], 0.06)
        assert_eq(w.applyButton.bg.colorTexture[3], 0.06)

        restoreCreateFrame()
    end,

    -- S2b: only Bright Baubles carried. The picker shows +75 x4 and the arrow
    -- hides because a single kind waits.
    paint_pick_state_with_only_bright_baubles = function(_, assert_eq)
        local frame = makeWorld()
        local w = Rows.Build(frame)
        local env = picker_env()
        local view = { poleWorn = true, poleID = 6256 }
        local carried = fish.Pick.Carried({ [6532] = 4 }, env.itemName, env.itemIcon)
        view.carried = carried
        view.picked = fish.Pick.Choose(carried, nil)
        local model = Rows.Model(view, env, nil, false)

        Rows.Paint(model, false)

        assert_eq(w.picker.bonus.text, "+75")
        assert_eq(w.picker.count.text, "x4")
        assert_eq(w.picker.arrow.shown, false)

        restoreCreateFrame()
    end,

    -- S4 (picker part): the pick state in combat. The picker is a plain
    -- (non-protected) button, so it still shows; its icon greys, the name goes
    -- grey and the arrow hides. The note says Equip and Apply return after the
    -- fight, the Apply backing greys and its shown flag stays nil because
    -- protected buttons are never shown or hidden in combat.
    paint_pick_state_in_combat = function(_, assert_eq)
        local frame = makeWorld()
        local w = Rows.Build(frame)
        local env = picker_env()
        local view = { poleWorn = true, poleID = 6256 }
        local carried = fish.Pick.Carried({ [6533] = 3, [6532] = 4 }, env.itemName, env.itemIcon)
        view.carried = carried
        view.picked = fish.Pick.Choose(carried, nil)
        local model = Rows.Model(view, env, nil, true)

        -- The Apply button starts with shown nil so the test can tell the
        -- combat skip of Show and Hide.
        w.applyButton.shown = nil

        Rows.Paint(model, true)

        -- The picker still shows in combat.
        assert_eq(w.picker.shown, true)
        assert_eq(w.picker.icon.desaturated, true)
        assert_eq(w.picker.name.textColor[1], 0.6)
        assert_eq(w.picker.name.textColor[2], 0.6)
        assert_eq(w.picker.name.textColor[3], 0.6)
        assert_eq(w.picker.arrow.shown, false)

        assert_eq(w.lureNote.text, "In combat. Equip and Apply return after the fight.")
        assert_eq(w.applyButton.bg.colorTexture[1], 0.25)
        assert_eq(w.applyButton.bg.colorTexture[2], 0.25)
        assert_eq(w.applyButton.bg.colorTexture[3], 0.25)
        assert_eq(w.applyButton.shown, nil)

        restoreCreateFrame()
    end,

    -- A lure on the pole greys in combat like every other icon here, and is
    -- live out of combat.
    paint_lure_on_combat_desaturates_icon = function(_, assert_eq)
        local frame = makeWorld()
        local w = Rows.Build(frame)
        local env = picker_env()
        env.lureInfo = function()
            return 265, 540000
        end
        local view = { poleWorn = true, poleID = 6256 }
        local inCombatModel = Rows.Model(view, env, 9, true)
        local outCombatModel = Rows.Model(view, env, 9, false)

        Rows.Paint(inCombatModel, true)
        assert_eq(w.lureIcon.desaturated, true)

        Rows.Paint(outCombatModel, false)
        assert_eq(w.lureIcon.desaturated, false)

        restoreCreateFrame()
    end,

    -- The picker hides again when a later paint moves the lure row out of the
    -- pick state: paint the S2 pick state, then paint the lure-on state.
    paint_picker_hides_again_when_lure_goes_on = function(_, assert_eq)
        local frame = makeWorld()
        local w = Rows.Build(frame)
        local env = picker_env()

        local view = { poleWorn = true, poleID = 6256 }
        local carried = fish.Pick.Carried({ [6533] = 3, [6532] = 4 }, env.itemName, env.itemIcon)
        view.carried = carried
        view.picked = fish.Pick.Choose(carried, nil)
        local pickModel = Rows.Model(view, env, nil, false)

        Rows.Paint(pickModel, false)
        assert_eq(w.picker.shown, true)

        env.lureInfo = function()
            return 265, 540000
        end
        local onModel = Rows.Model(view, env, 9, false)
        Rows.Paint(onModel, false)
        assert_eq(w.picker.shown, false)

        restoreCreateFrame()
    end,

    -- Paint with nil model or before Build does not error.
    paint_nil_model_or_before_build = function(_, assert_eq)
        -- Before Build: Rows.w is nil.
        Rows.w = nil
        local model = { pole = { state = "none" }, lure = { state = "none" } }
        Rows.Paint(model, false)

        -- After Build but nil model: still no error.
        local frame = makeWorld()
        Rows.Build(frame)
        Rows.Paint(nil, false)

        -- Model missing pole or lure table.
        Rows.Paint({ pole = {} }, false)
        Rows.Paint({ lure = {} }, false)

        restoreCreateFrame()
    end,

    -- L1: Paint the S2 state (pole worn, nothing on, both lures carried) then
    -- Rows.OnPickerClick opens the list: two rows shown, row 1 name
    -- "Aquadynamic Fish Attractor" bonus "+100 x3", row 2 "Bright Baubles"
    -- "+75 x4", Tabs.SetOffset called with 44, listOpen true.
    lure_list_open_on_picker_click = function(_, assert_eq)
        local frame, equip, apply = makeWorld()
        local w = Rows.Build(frame)
        local env = picker_env()
        local view = { poleWorn = true, poleID = 6256 }
        local carried = fish.Pick.Carried({ [6533] = 3, [6532] = 4 }, env.itemName, env.itemIcon)
        view.carried = carried
        view.picked = fish.Pick.Choose(carried, nil)
        local model = Rows.Model(view, env, nil, false)

        local offsetCalls = {}
        local savedSetOffset = fish.Tabs ~= nil and fish.Tabs.SetOffset or nil
        fish.Tabs = { SetOffset = function(px) offsetCalls[#offsetCalls + 1] = px end }

        Rows.Paint(model, false, carried)
        Rows.OnPickerClick()

        assert_eq(Rows.listOpen, true)
        assert_eq(Rows.list ~= nil, true)
        assert_eq(Rows.list.shown, true)

        -- Two rows shown.
        assert_eq(#Rows.listRows, 2)
        local row1 = Rows.listRows[1]
        local row2 = Rows.listRows[2]
        assert_eq(row1.shown, true)
        assert_eq(row2.shown, true)

        -- Row 1: Aquadynamic Fish Attractor, +100 x3.
        assert_eq(row1.name.text, "Aquadynamic Fish Attractor")
        assert_eq(row1.bonus.text, "+100")
        assert_eq(row1.count.text, "x3")

        -- Row 2: Bright Baubles, +75 x4.
        assert_eq(row2.name.text, "Bright Baubles")
        assert_eq(row2.bonus.text, "+75")
        assert_eq(row2.count.text, "x4")

        -- Tabs.SetOffset called with 44.
        assert_eq(#offsetCalls, 1)
        assert_eq(offsetCalls[1], 44)

        fish.Tabs.SetOffset = savedSetOffset
        restoreCreateFrame()
    end,

    -- L2: clicking the picker again closes the list.
    lure_list_click_again_closes = function(_, assert_eq)
        local frame = makeWorld()
        local w = Rows.Build(frame)
        local env = picker_env()
        local view = { poleWorn = true, poleID = 6256 }
        local carried = fish.Pick.Carried({ [6533] = 3, [6532] = 4 }, env.itemName, env.itemIcon)
        view.carried = carried
        view.picked = fish.Pick.Choose(carried, nil)
        local model = Rows.Model(view, env, nil, false)

        local offsetCalls = {}
        fish.Tabs = { SetOffset = function(px) offsetCalls[#offsetCalls + 1] = px end }

        Rows.Paint(model, false, carried)
        Rows.OnPickerClick()
        assert_eq(Rows.listOpen, true)

        Rows.OnPickerClick()
        assert_eq(Rows.listOpen, false)
        assert_eq(Rows.list.shown, false)
        assert_eq(offsetCalls[2], 0)

        fish.Tabs = nil
        restoreCreateFrame()
    end,

    -- L3: clicking row 2 calls Keys.SetPick(6532), closes the list,
    -- SetOffset(0), Bar.Refresh called once.
    lure_list_click_row_two_sets_pick = function(_, assert_eq)
        local frame = makeWorld()
        local w = Rows.Build(frame)
        local env = picker_env()
        local view = { poleWorn = true, poleID = 6256 }
        local carried = fish.Pick.Carried({ [6533] = 3, [6532] = 4 }, env.itemName, env.itemIcon)
        view.carried = carried
        view.picked = fish.Pick.Choose(carried, nil)
        local model = Rows.Model(view, env, nil, false)

        local pickedIDs = {}
        local refreshCount = 0
        local offsetCalls = {}

        fish.Keys = { SetPick = function(id) pickedIDs[#pickedIDs + 1] = id end }
        fish.Tabs = { SetOffset = function(px) offsetCalls[#offsetCalls + 1] = px end }
        fish.Bar = { Refresh = function() refreshCount = refreshCount + 1 end }

        Rows.Paint(model, false, carried)
        Rows.OnPickerClick()

        -- Simulate a row 2 click.
        Rows.ChooseRow(2)

        assert_eq(pickedIDs[1], 6532)
        assert_eq(Rows.listOpen, false)
        assert_eq(offsetCalls[2], 0)
        assert_eq(refreshCount, 1)

        fish.Keys = nil
        fish.Tabs = nil
        fish.Bar = nil
        restoreCreateFrame()
    end,

    -- L4: with one kind carried, OnPickerClick does not open the list.
    lure_list_one_kind_does_not_open = function(_, assert_eq)
        local frame = makeWorld()
        local w = Rows.Build(frame)
        local env = picker_env()
        local view = { poleWorn = true, poleID = 6256 }
        local carried = fish.Pick.Carried({ [6532] = 4 }, env.itemName, env.itemIcon)
        view.carried = carried
        view.picked = fish.Pick.Choose(carried, nil)
        local model = Rows.Model(view, env, nil, false)

        local offsetCalls = {}
        fish.Tabs = { SetOffset = function(px) offsetCalls[#offsetCalls + 1] = px end }

        Rows.Paint(model, false, carried)
        Rows.OnPickerClick()

        assert_eq(Rows.listOpen, false)
        assert_eq(#offsetCalls, 0)

        fish.Tabs = nil
        restoreCreateFrame()
    end,

    -- L5: list open, then Paint with inCombat true closes it; list open, then
    -- Paint a "lure on" model closes it; list open, then Paint with only one
    -- kind left closes it; with both kinds still carried a changed count 3 -> 2
    -- updates the row text "+100 x2".
    lure_list_sync_on_paint = function(_, assert_eq)
        local frame = makeWorld()
        local w = Rows.Build(frame)
        local env = picker_env()
        local view = { poleWorn = true, poleID = 6256 }
        local carried = fish.Pick.Carried({ [6533] = 3, [6532] = 4 }, env.itemName, env.itemIcon)
        view.carried = carried
        view.picked = fish.Pick.Choose(carried, nil)
        local pickModel = Rows.Model(view, env, nil, false)

        fish.Tabs = { SetOffset = function(px) end }

        -- Case 1: in combat closes the list.
        Rows.Paint(pickModel, false, carried)
        Rows.OnPickerClick()
        assert_eq(Rows.listOpen, true)

        Rows.Paint(pickModel, true, carried)
        assert_eq(Rows.listOpen, false)

        -- Case 2: lure on model closes the list.
        Rows.Paint(pickModel, false, carried)
        Rows.OnPickerClick()
        assert_eq(Rows.listOpen, true)

        env.lureInfo = function() return 265, 540000 end
        local onModel = Rows.Model(view, env, 9, false)
        Rows.Paint(onModel, false, carried)
        assert_eq(Rows.listOpen, false)

        -- Case 3: one kind left closes the list.
        env.lureInfo = function() return nil, nil end
        Rows.Paint(pickModel, false, carried)
        Rows.OnPickerClick()
        assert_eq(Rows.listOpen, true)

        local oneCarried = fish.Pick.Carried({ [6532] = 4 }, env.itemName, env.itemIcon)
        local oneView = { poleWorn = true, poleID = 6256 }
        oneView.carried = oneCarried
        oneView.picked = fish.Pick.Choose(oneCarried, nil)
        local oneModel = Rows.Model(oneView, env, nil, false)
        Rows.Paint(oneModel, false, oneCarried)
        assert_eq(Rows.listOpen, false)

        -- Case 4: both kinds still carried, changed count 3 -> 2 updates text.
        Rows.Paint(pickModel, false, carried)
        Rows.OnPickerClick()
        assert_eq(Rows.listOpen, true)

        local twoCarried = fish.Pick.Carried({ [6533] = 2, [6532] = 4 }, env.itemName, env.itemIcon)
        local twoView = { poleWorn = true, poleID = 6256 }
        twoView.carried = twoCarried
        twoView.picked = fish.Pick.Choose(twoCarried, nil)
        local twoModel = Rows.Model(twoView, env, nil, false)
        Rows.Paint(twoModel, false, twoCarried)
        assert_eq(Rows.listOpen, true)
        assert_eq(Rows.listRows[1].bonus.text, "+100")
        assert_eq(Rows.listRows[1].count.text, "x2")

        fish.Tabs = nil
        restoreCreateFrame()
    end,

    -- L5b: when the list is open and a kind runs out, the tab offset follows the
    -- new height: open with three kinds (66), then repaint with two (44).
    lure_list_refill_follows_the_new_height = function(_, assert_eq)
        local frame = makeWorld()
        local w = Rows.Build(frame)
        local env = picker_env()
        local view = { poleWorn = true, poleID = 6256 }
        local carried = fish.Pick.Carried({ [6533] = 3, [6532] = 4, [6530] = 2 }, env.itemName, env.itemIcon)
        view.carried = carried
        view.picked = fish.Pick.Choose(carried, nil)
        local pickModel = Rows.Model(view, env, nil, false)

        local offsetCalls = {}
        local hookCount = 0
        fish.Tabs = { SetOffset = function(px) offsetCalls[#offsetCalls + 1] = px end }
        Rows.onHeightChange = function() hookCount = hookCount + 1 end

        Rows.Paint(pickModel, false, carried)
        Rows.OnPickerClick()
        assert_eq(Rows.listOpen, true)
        assert_eq(offsetCalls[#offsetCalls], 66)

        local twoCarried = fish.Pick.Carried({ [6533] = 3, [6532] = 4 }, env.itemName, env.itemIcon)
        local twoView = { poleWorn = true, poleID = 6256 }
        twoView.carried = twoCarried
        twoView.picked = fish.Pick.Choose(twoCarried, nil)
        local twoModel = Rows.Model(twoView, env, nil, false)
        Rows.Paint(twoModel, false, twoCarried)

        assert_eq(Rows.listOpen, true)
        assert_eq(offsetCalls[#offsetCalls], 44)
        assert_eq(hookCount, 2)

        Rows.onHeightChange = nil
        fish.Tabs = nil
        restoreCreateFrame()
    end,

    -- L6: OpenList in combat (InCombatLockdown true) does nothing.
    lure_list_open_in_combat_does_nothing = function(_, assert_eq)
        local frame = makeWorld()
        local w = Rows.Build(frame)
        local env = picker_env()
        local view = { poleWorn = true, poleID = 6256 }
        local carried = fish.Pick.Carried({ [6533] = 3, [6532] = 4 }, env.itemName, env.itemIcon)
        view.carried = carried
        view.picked = fish.Pick.Choose(carried, nil)
        local model = Rows.Model(view, env, nil, false)

        _G.InCombatLockdown = function() return true end
        fish.Tabs = { SetOffset = function(px) end }

        Rows.Paint(model, false, carried)
        Rows.OnPickerClick()

        assert_eq(Rows.listOpen, false)

        restoreInCombatLockdown()
        fish.Tabs = nil
        restoreCreateFrame()
    end,

    -- L7: CloseList before anything was built does not error.
    lure_list_close_before_build_does_not_error = function(_, assert_eq)
        Rows.w = nil
        Rows.list = nil
        Rows.listOpen = false
        Rows.listRows = {}

        local ok, err = pcall(function()
            Rows.CloseList()
        end)
        assert_eq(ok, true)
    end,
}