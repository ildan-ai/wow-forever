-- Tests for the stats pane helpers in MehloGear/UI.lua: the pane's
-- layout numbers, the SheetModel built for a character entry, and the
-- stats scroll frame created when the window is built. The helpers are
-- pure and run directly; the frame build is exercised once with a
-- recording fake frame, because the real build is deferred until the
-- first Toggle.
local shared = ...

-- MehloGear loads into its own namespace, never the shared one.
local ns = {}

-- Permissive fake frame: every field (a child like .Inset or a method) is
-- the fake itself, and calling it returns the fake, so frame:Method() and
-- frame.Child:Method() both work.
local fakeFrame
fakeFrame = setmetatable({}, {
    __index = function() return fakeFrame end,
    __call = function() return fakeFrame end,
})

_G.CreateFrame = function() return fakeFrame end
_G.UISpecialFrames = {}
_G.SlashCmdList = {}
_G.UIParent = {}
_G.MehloGearDB = nil

for _, name in ipairs({ "Data.lua", "Weights.lua", "Judge.lua", "Sheet.lua", "UI.lua" }) do
    local chunk = loadfile("MehloGear/" .. name)
    assert(chunk, "cannot load MehloGear/" .. name)
    chunk("MehloGear", ns)
end
assert(type(ns.Gear) == "table", "Data.lua did not define ns.Gear")

local UI = ns.UI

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
    local bootNs = {}
    for _, file in ipairs({ "Data.lua", "Weights.lua", "Judge.lua", "Sheet.lua", "UI.lua" }) do
        local chunk = loadfile("MehloGear/" .. file)
        assert(chunk, "cannot load " .. file)
        chunk("MehloGear", bootNs)
    end
    bootNs.db = bootNs.Gear.EnsureDB({ settings = settings or {} })
    local function restore()
        for _, name in ipairs(names) do _G[name] = values[name] end
    end
    return bootNs, created, restore
end

-- The date formatter the tests hand in: it echoes both arguments so the
-- format string and the stamp show up in the footer verbatim.
local function dateFn(fmt, ts)
    return fmt .. "@" .. ts
end

-- The shared saved Brann entry: a warrior with the Arms tree chosen and
-- one captured stats snapshot with two panel rows.
local function brannEntry()
    return {
        guid = "g",
        record = {
            name = "Brann", class = "WARRIOR", level = 30, spec = 1,
            talents = {
                { name = "Arms", points = 11 },
                { name = "Fury", points = 0 },
                { name = "Protection", points = 0 },
            },
            stats = {
                capturedAt = 100,
                rows = {
                    STRENGTH = { value = 120, base = 100, pos = 20 },
                    MELEE_AP = { value = 300 },
                },
            },
        },
    }
end

-- Finds the model row with a key, or nil.
local function rowWith(model, key)
    for _, row in ipairs(model.rows) do
        if row.key == key then
            return row
        end
    end
    return nil
end

-- 1. The stats pane's layout numbers, pinned so the sheet column and the
-- model column keep their places.
function tests.StatsPaneNumbers(_, assert_eq)
    local stats = UI.StatsRect()
    assert_eq(stats.width, 210, "the stats column width")
    assert_eq(stats.gap, 8, "the gap around the stats column")
    assert_eq(stats.edge, 8, "the stats column's edge inset")
    assert_eq(stats.margin, 4, "the stats column's inner margin")
    assert_eq(UI.BuildLineTop(), -26, "the build line sits under the header")
    local priority = UI.PriorityRect()
    assert_eq(priority.bottom, 32, "the priority block's bottom offset")
    assert_eq(priority.height, 30, "the priority block's height")
    assert_eq(UI.MinWidth(), 644, "the window's minimum width")
    assert_eq(UI.MinHeight(), 590, "the window's minimum height")
    assert_eq(UI.SheetHeight(), 475, "the gear sheet's height")
    local model = UI.ModelRect()
    assert_eq(model.top, -70, "the model's top")
    assert_eq(model.bottom, 107, "the model's bottom")
    assert_eq(model.left, 49, "the model's left edge")
end

-- 2. A recorded character with a saved snapshot: talent line, agreed
-- priority, stamped footer, and the saved rows with highlights.
function tests.SheetModelSavedSnapshot(_, assert_eq)
    local m = UI.SheetModel(brannEntry(), false, nil, {}, dateFn)
    assert_eq(m.buildLine, "Arms 11 / Fury 0 / Protection 0", "the talent line")
    assert_eq(m.priorityLine,
        "Priority (your ruling): Damage per second > Strength = Attack Power",
        "the agreed priority line")
    assert_eq(m.footer, "Stats as of %Y-%m-%d %H:%M@100", "the stamped footer")
    assert_eq(#m.rows >= 2, true, "at least the header and one stat row")
    assert_eq(m.rows[1].kind, "header", "the first row is a header")
    assert_eq(m.rows[1].group, "BASE", "the first group is BASE")
    assert_eq(m.rows[2].key, "STRENGTH", "the first stat is strength")
    assert_eq(m.rows[2].text, "120", "the saved strength value")
    assert_eq(m.rows[2].highlight, true, "strength is highlighted by the priority")
    local ap = rowWith(m, "MELEE_AP")
    assert_eq(ap ~= nil, true, "the saved attack power row exists")
    assert_eq(ap.highlight, true, "attack power is highlighted too")
end

-- 3. A live snapshot beats the saved one: its rows alone are shown.
function tests.SheetModelLiveBeatsSaved(_, assert_eq)
    local live = {
        capturedAt = 200,
        rows = { STRENGTH = { value = 130 } },
    }
    local m = UI.SheetModel(brannEntry(), true, live, {}, dateFn)
    assert_eq(m.footer, "Live stats", "the live footer")
    local strength = rowWith(m, "STRENGTH")
    assert_eq(strength ~= nil, true, "the live strength row exists")
    assert_eq(strength.text, "130", "the live strength value")
    assert_eq(rowWith(m, "MELEE_AP"), nil,
        "rows come from the live snapshot only")
end

-- 4. The current character with no live snapshot still shows its saved stats.
function tests.SheetModelCurrentWithoutLiveUsesSaved(_, assert_eq)
    local m = UI.SheetModel(brannEntry(), true, nil, {}, dateFn)
    assert_eq(m.footer, "Stats as of %Y-%m-%d %H:%M@100", "the saved footer")
end

-- 5. A sibling-only character has nothing captured: empty lines and no rows.
function tests.SheetModelUnrecordedEntry(_, assert_eq)
    local entry = { guid = "g", unrecorded = true,
        record = { name = "Zed", class = "MAGE", level = 12 } }
    local m = UI.SheetModel(entry, false, nil, {}, dateFn)
    assert_eq(m.buildLine, "", "no talent line")
    assert_eq(m.priorityLine, "", "no priority line")
    assert_eq(m.footer, "Log in to capture stats", "the log-in footer")
    assert_eq(#m.rows, 0, "no rows")
end

-- 6. A recorded character without stats or talents is the same empty case.
function tests.SheetModelNoSnapshotOrTalents(_, assert_eq)
    local entry = { guid = "g",
        record = { name = "Zed", class = "MAGE", level = 12 } }
    local m = UI.SheetModel(entry, false, nil, {}, dateFn)
    assert_eq(m.buildLine, "", "no talent line")
    assert_eq(m.priorityLine, "", "no priority line")
    assert_eq(m.footer, "Log in to capture stats", "the log-in footer")
    assert_eq(#m.rows, 0, "no rows")
end

-- 7. A tree with no agreed priority says so, named after the talent tree.
function tests.SheetModelSilentTree(_, assert_eq)
    local entry = {
        guid = "g",
        record = {
            name = "Brann", class = "WARRIOR", level = 60, spec = 2,
            talents = {
                { name = "Arms", points = 0 },
                { name = "Fury", points = 31 },
                { name = "Protection", points = 0 },
            },
        },
    }
    local m = UI.SheetModel(entry, false, nil, {}, dateFn)
    assert_eq(m.priorityLine, "No agreed priority for Fury yet",
        "the silent tree's priority line")
end

-- 8. A collapsed group keeps the header but the collapsed state shows,
-- and the following visible row comes from the next group.
function tests.SheetModelCollapsedGroup(_, assert_eq)
    local m = UI.SheetModel(brannEntry(), false, nil, { BASE = true }, dateFn)
    assert_eq(m.rows[1].collapsed, true, "the BASE header is collapsed")
    assert_eq(m.rows[2].group, "MELEE", "the next row is in the MELEE group")
end

-- 9. No entry at all is the empty model.
function tests.SheetModelNilEntry(_, assert_eq)
    local m = UI.SheetModel(nil, false, nil, {}, dateFn)
    assert_eq(m.buildLine, "", "no talent line")
    assert_eq(m.priorityLine, "", "no priority line")
    assert_eq(m.footer, "Log in to capture stats", "the log-in footer")
    assert_eq(#m.rows, 0, "no rows")
end

-- 10. The window build creates the stats scroll frame under its global name.
function tests.FrameBuildsTheStatsPane(_, assert_eq)
    local bootNs, created, restore = boot(nil, 1920, 1080)
    pcall(bootNs.UI.Toggle)
    restore()
    assert_eq(created["MehloGearFrameStats"] ~= nil, true,
        "the stats scroll frame exists as MehloGearFrameStats")
end

return tests
