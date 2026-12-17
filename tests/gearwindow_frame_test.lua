-- Tests pinning how MehloGear/UI.lua builds and sizes the window frame:
-- the build-time size and anchor, the saved size and point, the resize
-- grip and the drag-stop save. The wiring is file-local, so each test
-- boots fresh addon files and drives UI.Toggle() with a recording fake frame.
local _ = ...
local tests = {}

-- A fake frame: methods that matter are real and recorded; any other
-- field or method is the fake itself, so chains like frame.Inset:SetPoint() work.
local function makeFake(created, name)
    local fake = { name = name, points = {}, sizes = {}, scripts = {}, hooks = {},
        width = 100, height = 100 }
    fake.SetSize = function(self, w, h) self.sizes[#self.sizes + 1] = { w, h }; self.width = w; self.height = h end
    fake.GetWidth = function(self) return self.width end
    fake.GetHeight = function(self) return self.height end
    fake.SetPoint = function(self, ...) self.points[#self.points + 1] = { ... } end
    fake.GetPoint = function(self) return unpack(rawget(self, "savedPoint") or { "CENTER", _G.UIParent, "CENTER", 0, 0 }) end
    fake.SetScript = function(self, event, fn) self.scripts[event] = fn end
    fake.HookScript = function(self, event, fn) self.hooks[event] = fn end
    fake.SetResizable = function(self, value) self.resizable = value end
    fake.SetResizeBounds = function(self, ...) self.bounds = { ... } end
    fake.StartSizing = function(self, ...) self.startSizing = { ... } end
    fake.StopMovingOrSizing = function(self) self.stops = (rawget(self, "stops") or 0) + 1 end
    fake.IsShown = function() return false end
    fake.CreateFontString = function() return makeFake(created, nil) end
    fake.CreateTexture = function() return makeFake(created, nil) end
    setmetatable(fake, { __index = function(self) return self end, __call = function(self) return self end })
    if name then created[name] = fake end
    return fake
end

-- Loads the addon files fresh and returns ns, the created frames by name and a restore function.
local function boot(settings, screenW, screenH)
    local names = { "CreateFrame", "UIParent", "UISpecialFrames", "SlashCmdList",
        "MehloGearFrame", "MehloGearDB", "SLASH_MEHLOGEAR1", "MehloGear_Toggle", "MehloGear_OnCompartmentClick" }
    local values = {}
    for _, name in ipairs(names) do values[name] = _G[name] end
    local created = {}
    _G.CreateFrame = function(_, name) return makeFake(created, name) end
    _G.UIParent = { GetWidth = function() return screenW end, GetHeight = function() return screenH end }
    _G.UISpecialFrames = {}
    _G.SlashCmdList = {}
    _G.MehloGearFrame = nil
    local ns = {}
    for _, file in ipairs({ "Data.lua", "Weights.lua", "Judge.lua", "Sheet.lua", "UI.lua" }) do
        local chunk = loadfile("MehloGear/" .. file)
        assert(chunk, "cannot load " .. file)
        chunk("MehloGear", ns)
    end
    ns.db = ns.Gear.EnsureDB({ settings = settings or {} })
    local function restore()
        for _, name in ipairs(names) do _G[name] = values[name] end
    end
    return ns, created, restore
end

local function savedTopLeft() -- a saved TOPLEFT placement, reused by two tests
    return { point = "TOPLEFT", relPoint = "TOPLEFT", x = 12, y = -30 }
end
local function assertLastSize(assert_eq, frame, w, h)
    local size = frame.sizes[#frame.sizes]
    assert_eq(size[1], w, "the last recorded width"); assert_eq(size[2], h, "the last recorded height")
end
local function assertLastPoint(assert_eq, frame, uiParent, point, rel, x, y)
    local p = frame.points[#frame.points]
    assert_eq(p[1], point, "the last recorded point")
    assert_eq(p[2], uiParent, "the frame anchors to the boot UIParent")
    assert_eq(p[3], rel, "the last recorded relative point")
    assert_eq(p[4], x, "the last recorded x")
    assert_eq(p[5], y, "the last recorded y")
end

-- 1. No saved settings: the build-time size, centred and resizable.
function tests.FreshWindowIsBuiltAtTheDefaultSizeCentreAndResizable(_, assert_eq)
    local ns, created, restore = boot(nil, 1920, 1080)
    local uiParent = _G.UIParent
    pcall(ns.UI.Toggle)
    restore()
    local frame = created["MehloGearFrame"]
    assert_eq(frame ~= nil, true, "the frame exists")
    assertLastSize(assert_eq, frame, 696, 562)
    assertLastPoint(assert_eq, frame, uiParent, "CENTER", "CENTER", 0, 0)
    assert_eq(frame.resizable, true, "the frame is resizable")
    local bounds = { 696, 562, 1920, 1080 }
    for index = 1, 4 do
        assert_eq(frame.bounds[index], bounds[index], "the resize bound " .. index)
    end
end

-- 2. A saved size and point are applied on the first build.
function tests.SavedSizeAndPointAreApplied(_, assert_eq)
    local ns, created, restore = boot(
        { windowWidth = 700, windowHeight = 800, windowPoint = savedTopLeft() },
        1920, 1080)
    local uiParent = _G.UIParent
    pcall(ns.UI.Toggle)
    restore()
    local frame = created["MehloGearFrame"]
    assert_eq(frame ~= nil, true, "the frame exists")
    assertLastSize(assert_eq, frame, 700, 800)
    assertLastPoint(assert_eq, frame, uiParent, "TOPLEFT", "TOPLEFT", 12, -30)
end

-- 3. A real grip drag resizes and saves the new size and position.
function tests.GripDragSavesTheNewSizeAndPoint(_, assert_eq)
    local ns, created, restore = boot({}, 1920, 1080)
    local uiParent = _G.UIParent
    pcall(ns.UI.Toggle)
    local frame = created["MehloGearFrame"]
    local grip = created["MehloGearFrameGrip"]
    assert_eq(grip ~= nil, true, "the grip exists as MehloGearFrameGrip")
    grip.scripts.OnMouseDown(grip, "LeftButton")
    assert_eq(frame.startSizing[1], "BOTTOMRIGHT", "the drag starts sizing")
    frame.width = 600
    frame.height = 700
    frame.savedPoint = { "TOPLEFT", uiParent, "TOPLEFT", 5, -6 }
    grip.scripts.OnMouseUp(grip)
    restore()
    assert_eq(ns.db.settings.windowWidth, 600, "the dragged width is saved")
    assert_eq(ns.db.settings.windowHeight, 700, "the dragged height is saved")
    assert_eq(ns.db.settings.windowPoint.point, "TOPLEFT", "the dragged point is saved")
    assert_eq(ns.db.settings.windowPoint.x, 5, "the dragged x is saved")
    assert_eq(ns.db.settings.windowPoint.y, -6, "the dragged y is saved")
end

-- 4. A grip click without a resize saves the position but no size: the size stays 696/562 between the mouse scripts.
function tests.GripClickWithoutAResizeSavesOnlyThePoint(_, assert_eq)
    local ns, created, restore = boot({}, 1920, 1080)
    local uiParent = _G.UIParent
    pcall(ns.UI.Toggle)
    local frame = created["MehloGearFrame"]
    local grip = created["MehloGearFrameGrip"]
    grip.scripts.OnMouseDown(grip, "LeftButton")
    frame.savedPoint = { "TOPLEFT", uiParent, "TOPLEFT", 5, -6 }
    grip.scripts.OnMouseUp(grip)
    restore()
    assert_eq(ns.db.settings.windowWidth, nil, "no resize means no saved width")
    assert_eq(ns.db.settings.windowHeight, nil, "no resize means no saved height")
    assert_eq(ns.db.settings.windowPoint ~= nil, true, "the point is still saved")
end

-- 5. A right click on the grip resets the saved size.
function tests.RightClickOnTheGripResetsTheSize(_, assert_eq)
    local ns, created, restore = boot(
        { windowWidth = 700, windowHeight = 800 }, 1920, 1080)
    pcall(ns.UI.Toggle)
    local frame = created["MehloGearFrame"]
    local grip = created["MehloGearFrameGrip"]
    grip.scripts.OnMouseDown(grip, "RightButton")
    restore()
    assert_eq(ns.db.settings.windowWidth, nil, "the reset drops the width")
    assert_eq(ns.db.settings.windowHeight, nil, "the reset drops the height")
    assertLastSize(assert_eq, frame, 696, 562)
end

-- 6. The window's own drag stop saves the moved position.
function tests.DragStopSavesTheWindowPoint(_, assert_eq)
    local ns, created, restore = boot({}, 1920, 1080)
    local uiParent = _G.UIParent
    pcall(ns.UI.Toggle)
    local frame = created["MehloGearFrame"]
    frame.savedPoint = { "BOTTOM", uiParent, "BOTTOM", 3, 4 }
    frame.scripts.OnDragStop(frame)
    restore()
    assert_eq(ns.db.settings.windowPoint.point, "BOTTOM", "the dragged point is saved")
    assert_eq(ns.db.settings.windowPoint.x, 3, "the dragged x is saved")
    assert_eq(ns.db.settings.windowPoint.y, 4, "the dragged y is saved")
    assert_eq(frame.stops, 1, "the drag stop ran StopMovingOrSizing once")
end

return tests
