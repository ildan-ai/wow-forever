-- Tests pinning how MehloGear/UI.lua folds item-info events into window
-- redraws: a burst of GET_ITEM_INFO_RECEIVED collapses into one queued
-- callback (a C_Timer.After walk), a failed load never redraws, an item
-- the shown character does not wear never redraws, and an equipment
-- change still redraws at once. The wiring is file-local, so each test
-- boots fresh addon files and drives the frame's OnEvent with a
-- recording fake frame.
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

-- Boots, poses as the warrior and opens the window once so the selection
-- lands on it. Returns ns, the frame and a cleanup that puts every global
-- back, ready to run before the asserts so even a failing assert leaves
-- the environment restored.
local function setup()
    local ns, created, restore = boot({}, 1920, 1080)
    local savedGuid, savedTimer = _G.UnitGUID, _G.C_Timer
    _G.UnitGUID = function() return "guid-war" end
    ns.db.characters["guid-war"] = { guid = "guid-war", name = "Brann", class = "WARRIOR", level = 40, lastSeen = 1,
        slots = { [1] = { itemID = 7000, link = "item:7000" } } }
    pcall(ns.UI.Toggle)
    local frame = created["MehloGearFrame"]
    frame.IsShown = function() return true end
    -- The first refresh makes the window select a character; the draw may
    -- stop part way under the fake frames, the selection is already made.
    pcall(ns.UI.Refresh)
    local function cleanup()
        _G.UnitGUID = savedGuid
        _G.C_Timer = savedTimer
        restore()
    end
    return ns, frame, cleanup
end

-- A timer fake that logs every queued callback, and a Refresh replaced by
-- a counter, both only after the window has picked its character.
local function armRedraws(ns)
    local queue = {}
    _G.C_Timer = { After = function(delay, fn) queue[#queue + 1] = { delay = delay, fn = fn } end }
    local redraws = 0
    ns.UI.Refresh = function() redraws = redraws + 1 end
    return queue, function() return redraws end
end

-- 1. A burst of item-info arrivals folds into one queued redraw, and a
-- later event can queue again once the timer has run.
function tests.ABurstOfItemInfoEventsFoldsIntoOneQueuedRedraw(_, assert_eq)
    local ns, frame, cleanup = setup()
    assert_eq(ns.UI.SelectedGuid(), "guid-war", "the window selected the warrior")
    local queue, redrawCount = armRedraws(ns)
    for _ = 1, 5 do
        frame.scripts.OnEvent(frame, "GET_ITEM_INFO_RECEIVED", 7000, true)
    end
    cleanup()
    assert_eq(#queue, 1, "five events queue exactly one callback")
    assert_eq(queue[1].delay, 0, "the callback runs on the next tick")
    assert_eq(redrawCount(), 0, "no redraw happens before the timer runs")
    queue[1].fn()
    assert_eq(redrawCount(), 1, "the queued callback redraws exactly once")
    frame.scripts.OnEvent(frame, "GET_ITEM_INFO_RECEIVED", 7000, true)
    assert_eq(#queue, 2, "an event after the timer queues a fresh callback, so the fold resets")
end

-- 2. A failed item load: no callback queued and no redraw.
function tests.AFailedItemLoadQueuesNothingAndRedrawsNothing(_, assert_eq)
    local ns, frame, cleanup = setup()
    local queue, redrawCount = armRedraws(ns)
    frame.scripts.OnEvent(frame, "GET_ITEM_INFO_RECEIVED", 7000, false)
    frame.scripts.OnEvent(frame, "GET_ITEM_INFO_RECEIVED", 7000, nil)
    cleanup()
    assert_eq(#queue, 0, "a failed load queues no callback")
    assert_eq(redrawCount(), 0, "a failed load redraws nothing")
end

-- 3. An item the shown character does not wear: no callback and no redraw.
function tests.AnItemTheShownCharacterDoesNotWearQueuesNothingAndRedrawsNothing(_, assert_eq)
    local ns, frame, cleanup = setup()
    local queue, redrawCount = armRedraws(ns)
    frame.scripts.OnEvent(frame, "GET_ITEM_INFO_RECEIVED", 9999, true)
    cleanup()
    assert_eq(#queue, 0, "a foreign item queues no callback")
    assert_eq(redrawCount(), 0, "a foreign item redraws nothing")
end

-- 4. An equipment change still redraws the window immediately.
function tests.AnEquipmentChangeStillRedrawsImmediately(_, assert_eq)
    local ns, frame, cleanup = setup()
    local queue, redrawCount = armRedraws(ns)
    frame.scripts.OnEvent(frame, "PLAYER_EQUIPMENT_CHANGED", 1)
    cleanup()
    assert_eq(redrawCount(), 1, "the equipment change redraws at once")
    assert_eq(#queue, 0, "the equipment change queues no callback")
end

return tests
