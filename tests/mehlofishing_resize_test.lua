-- Resize support of the bar: opening at the saved size, the resize bounds,
-- right-edge anchoring, wrap widths that follow a resize, and the corner grip.
-- Every global goes through put so it is restored afterwards, in the style of
-- tests/mehlofishing_core2_test.lua.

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

-- Combat state the grip test flips. InCombatLockdown reads this variable.
local combat = false

-- The fake world every build creates into: shared widget list plus the stubs.
local all = {}            -- every widget built by Build, order preserved
local frameClass         -- overridable so one test can drop SetResizeBounds
local createFrameStub

-- Fake widget. Fields are read with rawget where they matter; anything not
-- defined falls through to a no-op method via __index, so Bar.lua code that
-- calls methods like Hide/Show/SetTextColor/SetMovable never errors here.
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
        return rawget(self, "height") or 356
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

-- Frame class used for every build; swap it out to test missing setters.
frameClass = newWidget

createFrameStub = function(kind, name, parent, template)
    local f = frameClass(kind, name)
    f.parent = parent
    f.template = template
    all[#all + 1] = f
    return f
end

-- Load Data and Bar into a fresh namespace, as the other tests load them.
local function chunk(path, fish)
    local c = assert(loadfile(path), path)
    c("MehloFishing", fish)
end

local function loadFish()
    local fish = {}
    chunk("MehloFishing/Data.lua", fish)
    chunk("MehloFishing/Bar.lua", fish)
    return fish
end

local fish = loadFish()
local Bar = fish.Bar

-- Fresh database per call: settings filled with the shipped defaults so nothing
-- downstream trips on a missing table, and whatever windowSize/windowPoint the
-- caller asked for is set afterwards.
local function makeDB(extra)
    local db = {
        settings = {},
        characters = {},
        catches = {},
    }
    for k, v in pairs(fish.Data.DEFAULT_SETTINGS or {}) do db.settings[k] = v end
    for k, v in pairs(extra or {}) do db[k] = v end
    return db
end

-- Reset Bar.frame/Bar.w so Build always builds anew, install the fake client,
-- set fish.db, run Build, and hand back the frame. The class handed to
-- CreateFrame may be swapped out before the call (see the legacy-bounds test).
local function build(db, class)
    all = {}
    frameClass = class or newWidget
    Bar.frame = nil
    Bar.w = nil
    fish.db = db or makeDB()
    put("CreateFrame", createFrameStub)
    put("UIParent", newWidget("Frame", "UIParent"))
    put("UISpecialFrames", {})
    combat = false
    put("InCombatLockdown", function() return combat end)
    local ok, err = pcall(Bar.Build)
    restore()
    if not ok then error(err) end
    return Bar.frame
end

return {
    bar_opens_at_the_saved_size = function(_, eq)
        -- Saved size wins when usable.
        local frame = build(makeDB({ windowSize = { width = 420, height = 400 } }))
        eq(frame.width, 420); eq(frame.height, 400)
        -- No save: shipped size 330 x 356.
        frame = build(makeDB())
        eq(frame.width, 330); eq(frame.height, 356)
        -- A corrupt save clamps into the limits: 5000 -> 600, 1 -> 356.
        frame = build(makeDB({ windowSize = { width = 5000, height = 1 } }))
        eq(frame.width, 600); eq(frame.height, 356)
    end,

    bar_resize_bounds_are_set = function(_, eq)
        local frame = build(makeDB())
        eq(rawget(frame, "resizable"), true)
        local b = rawget(frame, "bounds")
        eq(#b, 4)
        eq(b[1], 300); eq(b[2], 356); eq(b[3], 600); eq(b[4], 520)
    end,

    bar_resize_bounds_fall_back_to_min_max_setters = function(_, eq)
        -- A frame class without SetResizeBounds (the field is nil, so type is
        -- not a function) must fall back to SetMinResize/SetMaxResize.
        local legacyClass = function(kind, name)
            local w = newWidget(kind, name)
            -- The fake's catch-all __index would return a no-op function for any
            -- missing key, so nil hides nothing; rawset with a boolean makes
            -- type(frame.SetResizeBounds) != "function".
            rawset(w, "SetResizeBounds", false)
            w.SetMinResize = function(self, a, b) self.minResize = { a, b } end
            w.SetMaxResize = function(self, a, b) self.maxResize = { a, b } end
            return w
        end
        local frame = build(makeDB(), legacyClass)
        local mr = rawget(frame, "minResize")
        local xr = rawget(frame, "maxResize")
        assert(mr ~= nil and xr ~= nil, "legacy setters were never called")
        eq(#mr, 2); eq(#xr, 2)
        eq(mr[1], 300); eq(mr[2], 356)
        eq(xr[1], 600); eq(xr[2], 520)
    end,

    every_right_aligned_row_hangs_from_the_right_edge_with_a_negative_x = function(_, eq)
        build(makeDB())
        local count = 0
        for _, w in ipairs(all) do
            for _, p in ipairs(w.points) do
                if p.point == "TOPRIGHT" then
                    -- Each TOPRIGHT row anchors to another TOPRIGHT and hangs
                    -- off the right edge with x <= 0; none may push past it.
                    eq(p.relPoint, "TOPRIGHT", "TOPRIGHT rows hang from a TOPRIGHT anchor")
                    assert(p.x ~= nil and p.x <= 0,
                        "TOPRIGHT x must be <= 0, got " .. tostring(p.x))
                    count = count + 1
                end
            end
        end
        -- Guard against passing empty: the layout carries five right rows
        -- (skill, keyValue, poleValue, lureValue, tripValue).
        assert(count >= 5, "expected at least 5 TOPRIGHT rows, saw " .. count)
    end,

    wrapping_rows_have_a_width_and_single_line_rows_do_not_wrap = function(_, eq)
        build(makeDB())
        local w = Bar.w
        local fw = 330
        -- The three rows that fold: width is WrapWidth(330, left).
        eq(rawget(w.next, "wordWrap"), true)
        eq(rawget(w.next, "width"), Bar.WrapWidth(fw, 62))
        eq(rawget(w.keyHelp, "wordWrap"), true)
        eq(rawget(w.keyHelp, "width"), Bar.WrapWidth(fw, 32))
        eq(rawget(w.poleNote, "wordWrap"), true)
        eq(rawget(w.poleNote, "width"), Bar.WrapWidth(fw, 32))
        -- Everything else stays one line.
        local single = {
            w.name, w.skill, w.keyLabel, w.keyValue,
            w.poleLabel, w.poleValue,
            w.lureLabel, w.lureValue, w.tripLabel, w.tripValue,
            w.splashText,
        }
        for i, row in ipairs(single) do
            eq(rawget(row, "wordWrap"), false, "row #" .. i .. " must not wrap")
        end
    end,

    widths_follow_the_frame_when_it_is_resized = function(_, eq)
        local frame = build(makeDB())
        frame.width = 500
        frame.scripts.OnSizeChanged()
        -- effective/breakdown: 500 - 16 - 16 = 468. next: 500 - 62 - 16 = 422.
        -- keyHelp/poleNote: 500 - 32 - 16 = 452.
        eq(Bar.w.effective.width, 468)
        eq(Bar.w.breakdown.width, 468)
        eq(Bar.w.next.width, 500 - 62 - 16)
        eq(Bar.w.keyHelp.width, 452)
        -- name keeps its room beside the skill line: floor(width - 130) = 370.
        eq(Bar.w.name.width, 370)
    end,

    -- The effective rows hang under the name and skill row (y 36) before the
    -- icon block: one single-line total at y -54, one folding breakdown at
    -- y -72, both spanning to the right margin; the first wrapped row after
    -- them (the Next line's icon) starts at y -104.
    effective_rows_sit_under_the_skill_row_and_wrap = function(_, eq)
        build(makeDB())
        local totalRow, breakRow, nextRow
        for _, widget in ipairs(all) do
            for _, p in ipairs(widget.points) do
                if p.rel == Bar.frame and p.point == "TOPLEFT" then
                    if p.y == -54 then totalRow = widget end
                    if p.y == -72 then breakRow = widget end
                    if p.y == -104 then nextRow = widget end
                end
            end
        end
        assert(totalRow ~= nil, "no TOPLEFT row at y -54 was built")
        assert(breakRow ~= nil, "no TOPLEFT row at y -72 was built")
        eq(rawget(totalRow, "wordWrap"), false)
        eq(rawget(breakRow, "wordWrap"), true)
        assert(type(rawget(breakRow, "width")) == "number",
            "the breakdown row needs a numeric wrapping width")
        -- The Next line follows the icon row, so its first point sits lower.
        assert(nextRow ~= nil, "no TOPLEFT row at y -104 was built")
        local firstPoint = rawget(nextRow, "points")[1]
        eq(firstPoint.y, -104)
    end,

    grip_saves_the_size_and_is_dead_in_combat = function(_, eq)
        local frame = build(makeDB())
        local grip
        for _, w in ipairs(all) do
            if w.name == "MehloFishingBarGrip" then grip = w; break end
        end
        assert(grip ~= nil, "grip was not created")

        -- build() restored every global before returning, so the combat stub is
        -- gone; re-install it to watch the grip handlers below. Restore at the
        -- very end, wrapping the body in pcall so restore() still runs when an
        -- assertion fails.
        local ok, err = pcall(function()
            put("InCombatLockdown", function() return combat end)

            -- Out of combat: pressing starts sizing on the bottom-right corner.
            combat = false
            frame.width = nil
            frame.height = nil
            frame.sizing = nil
            frame.stopped = nil
            grip.scripts.OnMouseDown(grip)
            -- rawget, not a plain read: the fake's catch-all __index would hand
            -- back a no-op function for an unset "sizing" and hide a missing one.
            eq(rawget(frame, "sizing"), "BOTTOMRIGHT")

            -- Release saves the current size (clamped by SaveSize into db).
            frame.width, frame.height = 450, 380
            grip.scripts.OnMouseUp(grip)
            eq(frame.stopped, true)
            local size = fish.db.windowSize
            eq(size.width, 450); eq(size.height, 380)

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