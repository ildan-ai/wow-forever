-- Window-level tests for the stash hooks in MehloGear/UI.lua: the green
-- glow that follows the selected character's upgrade slots, the stash
-- lines a slot hover shows under the item (and on an empty slot), and
-- the two times the window asks the stash to poll. The wiring is
-- file-local, so each test boots fresh addon files and drives
-- UI.Toggle() with recording fake frames.
local _ = ...
local tests = {}

-- A recording texture region: SetAtlas, SetBlendMode, SetPoint and
-- SetShown record their last values; the rest are quiet no-ops. Any
-- other field or method is the region itself, so it doubles as a font
-- string for the build's text calls.
local function makeRegion()
    local region = { atlas = nil, blendMode = nil, shown = nil, points = {} }
    function region:SetAtlas(atlas) self.atlas = atlas end
    function region:SetBlendMode(mode) self.blendMode = mode end
    function region:SetPoint(...) self.points[#self.points + 1] = { ... } end
    function region:SetShown(shown) self.shown = shown end
    function region:SetColorTexture() end
    function region:SetSize() end
    function region:SetTextColor() end
    function region:SetText() end
    setmetatable(region, { __index = function(self) return self end,
        __call = function(self) return self end })
    return region
end

-- A fake frame like gearwindow_frame_test.lua's, plus frameType (the
-- first CreateFrame argument) and textures that can be inspected.
-- Plain data fields read back nil instead of the fake itself, so
-- missing item data stays missing.
local PLAIN_FIELDS = { link = true, itemID = true, noEnchant = true,
    mehloStash = true, mehloLevel = true, mehloEnchant = true,
    slot = true, frameType = true }
local function makeFake(created, frameType, name)
    local fake = { frameType = frameType, name = name, points = {}, sizes = {},
        scripts = {}, hooks = {}, width = 100, height = 100 }
    fake.SetSize = function(self, w, h) self.sizes[#self.sizes + 1] = { w, h }; self.width = w; self.height = h end
    fake.GetWidth = function(self) return self.width end
    fake.GetHeight = function(self) return self.height end
    fake.SetPoint = function(self, ...) self.points[#self.points + 1] = { ... } end
    fake.GetPoint = function(self) return unpack(rawget(self, "savedPoint") or { "CENTER", _G.UIParent, "CENTER", 0, 0 }) end
    fake.SetScript = function(self, event, fn) self.scripts[event] = fn end
    fake.HookScript = function(self, event, fn) self.hooks[event] = fn end
    fake.IsShown = function(self) return self.visible ~= false end
    fake.CreateFontString = function() return makeRegion() end
    fake.CreateTexture = function() return makeRegion() end
    setmetatable(fake, { __index = function(self, key)
        if PLAIN_FIELDS[key] then return nil end
        return self
    end, __call = function(self) return self end })
    if name then created[name] = fake end
    return fake
end

-- Loads the addon files fresh and returns ns, the named frames, every
-- created fake in order and a restore function. The extra game globals
-- the tests stub are saved and restored too.
local function boot(settings)
    local names = { "CreateFrame", "UIParent", "UISpecialFrames", "SlashCmdList",
        "MehloGearFrame", "MehloGearDB", "SLASH_MEHLOGEAR1", "MehloGear_Toggle", "MehloGear_OnCompartmentClick",
        "UnitGUID", "C_Item", "C_Texture", "SetItemButtonTexture", "GameTooltip" }
    local values = {}
    for _, name in ipairs(names) do values[name] = _G[name] end
    local created = {}
    local all = {}
    _G.CreateFrame = function(frameType, name)
        local fake = makeFake(created, frameType, name)
        all[#all + 1] = fake
        return fake
    end
    _G.UIParent = { GetWidth = function() return 1920 end, GetHeight = function() return 1080 end }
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
    return ns, created, all, restore
end

-- The client globals Refresh and the hover scripts read; the tooltip
-- stub records every call in one ordered list.
local function gameStubs()
    local calls = {}
    local tooltip = { calls = calls }
    for _, name in ipairs({ "SetOwner", "SetHyperlink", "SetItemByID",
        "SetInventoryItem", "AddLine", "Show", "Hide" }) do
        tooltip[name] = function(self, ...)
            calls[#calls + 1] = { name = name, args = { ... } }
            if name == "SetInventoryItem" then return true end
        end
    end
    _G.UnitGUID = function() return "guid-b" end
    _G.C_Item = {
        GetItemInfoInstant = function(itemID) return itemID, nil, nil, nil, 134400 end,
        GetItemInfo = function() return nil end,
    }
    _G.C_Texture = { GetAtlasInfo = function() return { width = 1 } end }
    _G.SetItemButtonTexture = function() end
    _G.GameTooltip = tooltip
    return tooltip
end

-- The stash stub set before UI.Toggle(); polls counts Poll calls.
local function stashStub(ns)
    local polls = { n = 0 }
    ns.Stash = {
        HasUpgrade = function(guid, slot) return guid == "guid-b" and slot == 5 end,
        Lines = function(guid, slot)
            if guid == "guid-b" and (slot == 5 or slot == 1) then
                return { { text = "stash line", r = 0, g = 0.8, b = 0 } }
            end
            return {}
        end,
        Poll = function() polls.n = polls.n + 1 end,
    }
    return polls
end

-- One saved character whose head slot holds an item; the stash stub
-- flags slot 5 as the upgrade.
local function savedDB()
    return { version = 1, characters = {
        ["guid-b"] = { guid = "guid-b", name = "Sila", class = "ROGUE",
            level = 40, lastSeen = 1,
            slots = { [1] = { itemID = 7000, link = "[Old Helm]", itemLevel = 10 } } },
    } }
end

local function findSlotButton(all, slot)
    for _, fake in ipairs(all) do
        if fake.frameType == "ItemButton" and fake.slot == slot then
            return fake
        end
    end
end

local function findNamedFrame(created, name)
    return created[name]
end

-- Boots, opens the window and refreshes with the current character
-- selected; returns everything a test inspects.
local function openWindow(settings)
    local ns, created, all, restore = boot(settings)
    local tooltip = gameStubs()
    local polls = stashStub(ns)
    ns.db = savedDB()
    local ok, err = pcall(ns.UI.Toggle)
    if ok then
        local frame = findNamedFrame(created, "MehloGearFrame")
        frame.IsShown = function() return true end
        ok, err = pcall(ns.UI.Refresh)
    end
    if not ok then
        restore()
        error(err)
    end
    return ns, created, all, tooltip, polls, restore
end

-- 1. The glow lands on the slot the stash says is an upgrade, and on
-- no other slot.
function tests.SlotGlowFollowsIndex(_, assert_eq)
    local ns, created, all, tooltip, polls, restore = openWindow()
    local ok, err = pcall(function()
        local upgrade = findSlotButton(all, 5)
        local glow = upgrade.mehloStash
        assert_eq(glow ~= nil, true, "the upgrade slot has a glow")
        assert_eq(glow.atlas, "bags-glow-green", "the glow uses the green atlas")
        assert_eq(glow.blendMode, "ADD", "the glow blends additively")
        assert_eq(glow.shown, true, "the upgrade slot's glow is shown")
        assert_eq(glow.points[1][1], "CENTER", "the glow is centered on the slot")
        local plain = findSlotButton(all, 1)
        local plainGlow = plain.mehloStash
        assert_eq(plainGlow == nil or plainGlow.shown == false, true,
            "the non-upgrade slot shows no glow")
    end)
    restore()
    assert(ok, err)
end

-- 2. Hovering a filled slot shows the item first, then the stash line,
-- then shows the tooltip.
function tests.HoverAddsLinesUnderItem(_, assert_eq)
    local ns, created, all, tooltip, polls, restore = openWindow()
    local ok, err = pcall(function()
        local button = findSlotButton(all, 1)
        button.noEnchant = false -- keep the item content the only line before the stash
        button.scripts.OnEnter(button)
        local calls = tooltip.calls
        assert_eq(#calls, 4, "four tooltip calls")
        assert_eq(calls[1].name, "SetOwner", "the tooltip is owned by the slot first")
        assert_eq(calls[2].name, "SetInventoryItem",
            "the current character reads the worn item")
        assert_eq(calls[2].args[1], "player", "the inventory read is for the player")
        assert_eq(calls[2].args[2], 1, "the inventory read is for slot 1")
        assert_eq(calls[3].name, "AddLine", "the stash line follows the item")
        assert_eq(calls[3].args[1], "stash line", "the stash line's text")
        assert_eq(calls[3].args[2], 0, "the stash line's red")
        assert_eq(calls[3].args[3], 0.8, "the stash line's green")
        assert_eq(calls[3].args[4], 0, "the stash line's blue")
        assert_eq(calls[4].name, "Show", "the tooltip shows last")
    end)
    restore()
    assert(ok, err)
end

-- 3. An empty slot with a stash line still shows just that line; an
-- empty slot without lines shows nothing at all.
function tests.HoverEmptySlotShowsOnlyStash(_, assert_eq)
    local ns, created, all, tooltip, polls, restore = openWindow()
    local ok, err = pcall(function()
        local withLines = findSlotButton(all, 5)
        withLines.scripts.OnEnter(withLines)
        local calls = tooltip.calls
        assert_eq(#calls, 3, "SetOwner, AddLine and Show only")
        assert_eq(calls[1].name, "SetOwner", "the tooltip is owned by the slot")
        assert_eq(calls[2].name, "AddLine", "the stash line is added")
        assert_eq(calls[2].args[1], "stash line", "the stash line's text")
        assert_eq(calls[2].args[2], 0, "the stash line's red")
        assert_eq(calls[2].args[3], 0.8, "the stash line's green")
        assert_eq(calls[2].args[4], 0, "the stash line's blue")
        assert_eq(calls[3].name, "Show", "the tooltip shows")
        for _, call in ipairs(calls) do
            assert_eq(call.name == "SetInventoryItem" or call.name == "SetHyperlink"
                or call.name == "SetItemByID", false,
                "an empty slot reads no item for the tooltip")
        end

        tooltip.calls = {}
        local silent = findSlotButton(all, 7)
        silent.scripts.OnEnter(silent)
        for _, call in ipairs(tooltip.calls) do
            assert_eq(call.name == "SetOwner" or call.name == "AddLine"
                or call.name == "Show", false,
                "an empty slot without stash lines stays silent")
        end
    end)
    restore()
    assert(ok, err)
end

-- 4. Opening the window polls the stash once, and the once-a-second
-- stats timer polls again on its refresh tick but not between ticks.
function tests.OnShowPolls(_, assert_eq)
    local ns, created, all, tooltip, polls, restore = openWindow()
    local ok, err = pcall(function()
        local frame = findNamedFrame(created, "MehloGearFrame")
        polls.n = 0
        frame.scripts.OnShow(frame)
        assert_eq(polls.n, 1, "the OnShow script polled the stash once")
        frame.IsShown = function() return true end
        local pane
        for _, fake in ipairs(all) do
            if type(fake.scripts.OnUpdate) == "function" then
                pane = fake
            end
        end
        assert_eq(pane ~= nil, true, "the stats pane has an OnUpdate script")
        pane.scripts.OnUpdate(pane, 1.5)
        assert_eq(polls.n, 2, "the timer's refresh tick polls the stash")
        pane.scripts.OnUpdate(pane, 0.2)
        assert_eq(polls.n, 2, "a sub-second tick polls nothing")
    end)
    restore()
    assert(ok, err)
end

-- 5. With no stash loaded the window and its hovers still work, and
-- nothing claims a stash line.
function tests.NoStashNoError(_, assert_eq)
    local ns, created, all, restore = boot()
    local tooltip = gameStubs()
    ns.db = savedDB()
    local ok, err = pcall(function()
        ns.Stash = nil
        pcall(ns.UI.Toggle)
        local frame = findNamedFrame(created, "MehloGearFrame")
        frame.IsShown = function() return true end
        pcall(ns.UI.Refresh)
        local button = findSlotButton(all, 1)
        button.noEnchant = false
        button.scripts.OnEnter(button)
        for _, call in ipairs(tooltip.calls) do
            assert_eq(call.name == "AddLine", false, "no stash line is added")
        end
    end)
    restore()
    assert(ok, err)
end

-- 6. Two unrecorded sibling rows (same first name, different surnames,
-- read from the sibling saves) name themselves fully on hover.

function tests.UnrecordedRowHoverShowsFullName(_, assert_eq)
    local savedBags = _G.MehloBagsDB
    local savedSkills = _G.MehloSkillsDB
    local ok, err = pcall(function()
        _G.MehloBagsDB = { characters = {
            ["guid-om"] = { name = "Mehl", surname = "Om" },
            ["guid-oa"] = { name = "Mehl", surname = "Oa" },
        } }
        _G.MehloSkillsDB = nil
        local ns, created, all, tooltip, polls, restore = openWindow()
        local innerOk, innerErr = pcall(function()
            -- Fire the OnEnter script of every sidebar row (rows carry a
            -- numeric .index) and collect the tooltip's AddLine texts.
            local lines = {}
            for _, fake in ipairs(all) do
                if fake.frameType == "Button"
                    and type(rawget(fake, "index")) == "number"
                    and type(fake.scripts.OnEnter) == "function" then
                    fake.scripts.OnEnter(fake)
                end
            end
            for _, call in ipairs(tooltip.calls) do
                if call.name == "AddLine" then
                    lines[#lines + 1] = call.args[1]
                end
            end
            local sawOm, sawOa = false, false
            for _, text in ipairs(lines) do
                if text == "Log in on Mehl Om to record gear." then
                    sawOm = true
                end
                if text == "Log in on Mehl Oa to record gear." then
                    sawOa = true
                end
            end
            assert_eq(sawOm, true, "a hover names Mehl Om in full")
            assert_eq(sawOa, true, "a hover names Mehl Oa in full")
        end)
        restore()
        if not innerOk then
            error(innerErr, 0)
        end
    end)
    _G.MehloBagsDB = savedBags
    _G.MehloSkillsDB = savedSkills
    assert(ok, err)
end

return tests
