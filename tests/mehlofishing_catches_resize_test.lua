-- Resize and position support of the catches window: opening at the saved size,
-- the resize bounds, the corner grip saving the size, and a drag end saving
-- the point. The fake widgets copy tests/mehlofishing_resize_test.lua (the bar's
-- version); every global goes through put so it is restored afterwards.

local G = _G
local saved = {}
local function put(name, value)
    if saved[name] == nil then saved[name] = { has = G[name] ~= nil, old = G[name] } end
    G[name] = value
end
local function restore()
    for n, r in pairs(saved) do
        if r.has then G[n] = r.old else G[n] = nil end
    end
    saved = {}
end

-- Combat state InCombatLockdown reads; controllable from a test.
local combat = false

-- The fake world every build creates into: shared widget list plus the stubs.
local all = {}            -- every widget built by Build, order preserved
local createFrameStub

-- Fake widget: recorded points, width/height/wordWrap/resizable/bounds,
-- scripts, StartSizing, StopMovingOrSizing, CreateFontString/CreateTexture
-- appending to the shared `all` list, and a catch-all __index no-op so any
-- method (Hide/Show/SetTextColor/...) never errors here. Fields that matter
-- are read with rawget where they matter.
local function newWidget(kind, name)
    local w = {
        kind = kind,
        name = name,
        points = {},
        width = nil,
        height = nil,
        wordWrap = nil,
        resizable = nil,
        bounds = nil,
        scripts = {},
        children = {},
        texts = {},
    }
    setmetatable(w, {
        __index = function(_, key)
            return function() end
        end,
    })
    -- Refresh only fills a frame it counts as shown.
    function w:IsShown()
        return true
    end
    -- GetPoint answers whatever getPoint holds, unpacked, when set.
    function w:GetPoint(n)
        local gp = self.getPoint
        if gp == nil then return nil end
        return unpack(gp)
    end
    function w:SetPoint(point, rel, relPoint, x, y)
        self.points[#self.points + 1] = { point = point, rel = rel, relPoint = relPoint, x = x, y = y }
    end
    function w:ClearAllPoints()
        self.points = {}
    end
    function w:SetWidth(v)
        self.width = v
    end
    function w:SetHeight(v)
        self.height = v
    end
    function w:GetWidth()
        return rawget(self, "width") or 330
    end
    function w:GetHeight()
        return rawget(self, "height") or 316
    end
    function w:SetSize(wid, hei)
        self.width = wid
        self.height = hei
    end
    function w:SetWordWrap(v)
        self.wordWrap = v
    end
    function w:SetResizable(v)
        self.resizable = v
    end
    function w:SetResizeBounds(a, b, c, d)
        self.bounds = { a, b, c, d }
    end
    function w:SetScript(scriptName, handler)
        self.scripts[scriptName] = handler
    end
    function w:StartSizing(point)
        self.sizing = point
    end
    function w:StopMovingOrSizing()
        self.stopped = true
    end
    function w:CreateFontString(...)
        local f = newWidget("FontString", nil)
        all[#all + 1] = f
        return f
    end
    function w:CreateTexture(...)
        local t = newWidget("Texture", nil)
        all[#all + 1] = t
        return t
    end
    return w
end

-- ScrollFrame creation goes through CreateFrame as well: the stub returns a
-- widget for any kind.
createFrameStub = function(kind, name, parent, template)
    local f = newWidget(kind, name)
    f.parent = parent
    f.template = template
    all[#all + 1] = f
    return f
end

-- Load Data, Catches and CatchesWindow into a fresh namespace, as
-- tests/mehlofishing_window_test.lua does.
local function chunk(path, fish)
    local c = assert(loadfile(path), path)
    c("MehloFishing", fish)
end

local fish = {}
chunk("MehloFishing/Data.lua", fish)
chunk("MehloFishing/Catches.lua", fish)
chunk("MehloFishing/CatchesWindow.lua", fish)
local Window = fish.CatchesWindow

-- build() restores every global before returning, so Show/Refresh inside a test
-- would fail on a missing time/UnitGUID. Re-install them for the duration of fn
-- and always restore afterwards, even when fn raises.
local function withLiveClient(fn)
    put("time", function() return 1000 end)
    put("UnitGUID", function() return "Player-1" end)
    local ok, err = pcall(fn)
    restore()
    if not ok then error(err) end
end

-- Fresh database per call: settings filled with the shipped defaults, and the
-- sample log the window draws. catchesPoint/catchesSize ride along in extra.
local function makeDB(extra)
    local db = {
        settings = {},
        characters = {},
        catches = {
            ["Player-1"] = {
                ["Zone A"] = { [6256] = { count = 2, first = 1, last = 2 } },
                ["Zone B"] = {
                    [6256] = { count = 1, first = 1, last = 2 },
                    [6258] = { count = 3, first = 1, last = 2 },
                },
            },
        },
    }
    for k, v in pairs(fish.Data.DEFAULT_SETTINGS or {}) do db.settings[k] = v end
    for k, v in pairs(extra or {}) do db[k] = v end
    return db
end

-- Reset every module-level handle so Build always builds anew, install the fake
-- client, set fish.db, run Build, and hand back the frame.
local function build(db)
    all = {}
    Window.frame = nil
    Window.header = nil
    Window.footer = nil
    Window.empty = nil
    Window.scroll = nil
    Window.content = nil
    Window.pool = nil
    fish.db = db or makeDB()
    put("CreateFrame", createFrameStub)
    put("UIParent", newWidget("Frame", "UIParent"))
    put("UISpecialFrames", {})
    combat = false
    put("InCombatLockdown", function() return combat end)
    put("UnitGUID", function() return "Player-1" end)
    put("time", function() return 1000 end)
    local ok, err = pcall(Window.Build)
    restore()
    if not ok then error(err) end
    return Window.frame
end

return {
    -- Size round trip: a saved size opens, the grip saves a moved size, and a
    -- fresh build reopens at it. Without a save the shipped size wins; a corrupt
    -- save clamps into the limits.
    catches_size_round_trips = function(_, eq)
        local frame = build(makeDB({ catchesSize = { width = 450, height = 400 } }))
        eq(frame.width, 450); eq(frame.height, 400)

        -- Drag the grip out: release saves the new size and stops sizing.
        local grip
        for _, w in ipairs(all) do
            if w.name == "MehloFishingCatchesGrip" then grip = w; break end
        end
        assert(grip ~= nil, "grip was not created")
        frame.width, frame.height = 520, 380
        grip.scripts.OnMouseUp(grip)
        eq(frame.stopped, true)
        local size = fish.db.catchesSize
        assert(type(size) == "table", "catchesSize was never saved")
        eq(size.width, 520); eq(size.height, 380)

        -- A fresh build opens at the just-saved size.
        frame = build(makeDB({ catchesSize = { width = size.width, height = size.height } }))
        eq(frame.width, 520); eq(frame.height, 380)

        -- No save: the shipped 400 x 330.
        frame = build(makeDB())
        eq(frame.width, 400); eq(frame.height, 330)
        -- Corrupt save clamps into the limits: 5000 -> 700, 1 -> 220.
        frame = build(makeDB({ catchesSize = { width = 5000, height = 1 } }))
        eq(frame.width, 700); eq(frame.height, 220)
    end,

    -- Resizing is on, and all four bounds land on one setter call.
    catches_resize_bounds_are_set = function(_, eq)
        local frame = build(makeDB())
        eq(rawget(frame, "resizable"), true)
        local b = rawget(frame, "bounds")
        assert(type(b) == "table", "bounds were never set")
        eq(#b, 4)
        eq(b[1], 320); eq(b[2], 220); eq(b[3], 700); eq(b[4], 700)
    end,

    -- Position round trip: an OnDragStop against UIParent persists the anchor,
    -- and a fresh build replays it through SetPoint.
    catches_position_round_trips = function(_, eq)
        local frame = build(makeDB())
        frame.getPoint = { "TOPLEFT", nil, "TOPLEFT", 12, -34 }
        frame.scripts.OnDragStop()
        local pt = fish.db.catchesPoint
        assert(type(pt) == "table", "catchesPoint was never saved")
        eq(pt.point, "TOPLEFT"); eq(pt.relPoint, "TOPLEFT")
        eq(pt.x, 12); eq(pt.y, -34)

        local fresh = build(makeDB({ catchesPoint = pt }))
        local found = false
        for _, p in ipairs(fresh.points) do
            if p.point == "TOPLEFT" and p.relPoint == "TOPLEFT"
                and p.x == 12 and p.y == -34 then
                -- build() restored UIParent after Building, so check the name
                -- the fake widget kept instead of the live global.
                assert(p.rel ~= nil and rawget(p.rel, "name") == "UIParent", "fresh frame must anchor under UIParent")
                found = true
            end
        end
        assert(found, "fresh build never replayed the saved point")
    end,

    -- Show after Build draws: every TOPRIGHT anchor sits on or left of the frame's
    -- right edge (negative x), and at least four such anchors exist.
    catches_right_aligned_text_hangs_from_the_right_with_a_negative_x = function(_, eq)
        local frame = build(makeDB())
        withLiveClient(function()
            Window.Show()
        end)
        local count = 0
        for _, w in ipairs(all) do
            for _, p in ipairs(w.points) do
                if p.point == "TOPRIGHT" then
                    assert(type(p.x) == "number" and p.x <= 0, "TOPRIGHT anchor must hang with a negative x")
                    count = count + 1
                end
            end
        end
        assert(count >= 4, "expected at least 4 TOPRIGHT anchors, got " .. count)
    end,

    -- The footer folds onto more lines, the header stays one line; Refresh gives
    -- every pool text column its measured width with wrapping off.
    catches_wrapping_lines_have_a_width_and_names_do_not_wrap = function(_, eq)
        local frame = build(makeDB())
        withLiveClient(function()
            Window.Show()
            eq(rawget(Window.footer, "wordWrap"), true)
            eq(rawget(Window.footer, "width"), rawget(frame, "width") - 32)
            eq(rawget(Window.header, "wordWrap"), false)
            assert(#Window.pool > 0, "no pool lines were drawn")
            for _, widgets in ipairs(Window.pool) do
                eq(rawget(widgets.text, "wordWrap"), false)
                eq(rawget(widgets.text, "width"), Window.TextWidth(rawget(frame, "width") - 42))
            end
        end)
    end,

    -- A resize reflows through OnSizeChanged, and the next Refresh measures any
    -- new pool line against the widened content frame.
    catches_widths_follow_a_resize_and_late_lines = function(_, eq)
        local frame = build(makeDB({ catchesSize = { width = 400, height = 330 } }))
        withLiveClient(function()
            eq(rawget(frame, "width"), 400)
            frame.width = 500
            frame.scripts.OnSizeChanged()
            eq(rawget(Window.footer, "width"), 468)
            eq(rawget(Window.content, "width"), 458)
            -- More catches than the old pool held, so Refresh builds late lines.
            fish.db.catches["Player-1"]["Zone C"] = {}
            for id = 6300, 6319 do
                fish.db.catches["Player-1"]["Zone C"][id] = { count = 1, first = 1, last = 2 }
            end
            Window.Refresh()
            for _, widgets in ipairs(Window.pool) do
                eq(rawget(widgets.text, "width"), Window.TextWidth(458))
            end
        end)
    end,

    -- While combat holds the grip is dead: pressing leaves sizing unset; out of
    -- it presses start sizing on the bottom-right corner.
    catches_grip_is_dead_in_combat = function(_, eq)
        local frame = build(makeDB())
        local grip
        for _, w in ipairs(all) do
            if w.name == "MehloFishingCatchesGrip" then grip = w; break end
        end
        assert(grip ~= nil, "grip was not created")

        -- build() restored every global before returning, so the combat stub is
        -- gone; install it inside the test like the bar's version does, and keep
        -- restore() running even when an assertion fails.
        local ok, err = pcall(function()
            put("InCombatLockdown", function() return combat end)

            -- Out of combat: pressing starts sizing on the bottom-right corner.
            combat = false
            frame.sizing = nil
            grip.scripts.OnMouseDown(grip)
            -- rawget, not a plain read: the fake's catch-all __index would hand
            -- back a no-op function for an unset "sizing" and hide a missing one.
            eq(rawget(frame, "sizing"), "BOTTOMRIGHT")

            -- In combat: pressing does nothing, so sizing stays unset.
            frame.sizing = nil
            combat = true
            grip.scripts.OnMouseDown(grip)
            eq(rawget(frame, "sizing"), nil)
        end)
        restore()
        if not ok then error(err) end
    end,
}