-- Pure helper tests for the stash glow and stash tooltip lines in
-- MehloGear/UI.lua: the glow is created once per button and toggled, a
-- missing atlas API degrades to a quiet no-op, and stash lines are
-- forwarded to the tooltip in order and never escape a broken stash.
local _ = ...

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

local savedAtLoad = {
    CreateFrame = _G.CreateFrame,
    UISpecialFrames = _G.UISpecialFrames,
    SlashCmdList = _G.SlashCmdList,
    UIParent = _G.UIParent,
    MehloGearDB = _G.MehloGearDB,
}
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

for name, value in pairs(savedAtLoad) do
    _G[name] = value
end

local UI = ns.UI

local tests = {}

-- Call a helper through pcall: it must never raise, so a raise is a
-- failure with the error kept in the message.
local function safe(fn, ...)
    local results = { pcall(fn, ...) }
    if not results[1] then
        error("call raised: " .. tostring(results[2]), 2)
    end
    return unpack(results, 2)
end

-- A region stub that records the atlas, blend mode, anchor and shown
-- state it is given.
local function glowRegion()
    local r = { shown = nil, atlas = nil, blend = nil, point = nil }
    function r:SetAtlas(atlas, useSize)
        self.atlas = atlas
        self.atlasUseSize = useSize
    end
    function r:SetBlendMode(mode) self.blend = mode end
    function r:SetPoint(...) self.point = { ... } end
    function r:SetShown(shown) self.shown = shown end
    return r
end

-- A button stub whose CreateTexture counts its calls and hands out
-- fresh region stubs.
local function glowButton()
    local button = { createTextureCalls = 0 }
    function button:CreateTexture(_, layer)
        self.createTextureCalls = self.createTextureCalls + 1
        self.createdLayer = layer
        return glowRegion()
    end
    return button
end

-- A C_Texture stub that records the atlas name it was asked about.
local function atlasClient(atlas)
    local client = { lookedUp = nil }
    function client.GetAtlasInfo(name)
        client.lookedUp = name
        return atlas
    end
    return client
end

function tests.GlowCreatesOnceAndToggles(_, assert_eq)
    local saved = _G.C_Texture
    _G.C_Texture = atlasClient({ width = 1 })
    local button = glowButton()
    local ok1, res1 = pcall(UI.ApplyStashGlow, button, true)
    local lookedUp = _G.C_Texture.lookedUp
    _G.C_Texture = saved
    assert(ok1, res1)
    assert_eq(res1, true, "the first on call shows the glow")
    assert_eq(lookedUp, "bags-glow-green", "the stash glow atlas is looked up")
    assert_eq(button.createTextureCalls, 1, "one texture created")
    local glow = button.mehloStash
    assert_eq(glow ~= nil, true, "the glow is stored on the button")
    assert_eq(glow.atlas, "bags-glow-green", "the glow texture wears the atlas")
    assert_eq(glow.atlasUseSize, true, "SetAtlas got useSize true")
    assert_eq(glow.blend, "ADD", "the glow blends additively")
    assert_eq(glow.point[1], "CENTER", "anchored at the center")
    assert_eq(glow.point[2], button, "anchored to the button")
    assert_eq(glow.point[3], "CENTER", "from the center")
    assert_eq(glow.shown, true, "the glow is shown")

    local ok2, res2 = pcall(UI.ApplyStashGlow, button, false)
    _G.C_Texture = saved
    assert(ok2, res2)
    assert_eq(res2, false, "the off call reports the glow hidden")
    assert_eq(button.mehloStash.shown, false, "the glow is hidden")
    assert_eq(button.createTextureCalls, 1, "no second texture")

    local ok3, res3 = pcall(UI.ApplyStashGlow, button, true)
    _G.C_Texture = saved
    assert(ok3, res3)
    assert_eq(res3, true, "the second on call shows it again")
    assert_eq(button.mehloStash.shown, true, "the glow is shown again")
    assert_eq(button.createTextureCalls, 1, "the glow was created exactly once")
end

function tests.GlowGuardsAbsentAtlas(_, assert_eq)
    local saved = _G.C_Texture
    local cases = {
        { name = "no C_Texture at all", setup = function() _G.C_Texture = nil end },
        { name = "C_Texture without GetAtlasInfo", setup = function() _G.C_Texture = {} end },
        { name = "GetAtlasInfo returns nil", setup = function() _G.C_Texture = atlasClient(nil) end },
    }
    for _, case in ipairs(cases) do
        case.setup()
        local button = glowButton()
        local okOn, resOn = pcall(UI.ApplyStashGlow, button, true)
        case.setup()
        local okOff, resOff = pcall(UI.ApplyStashGlow, button, false)
        _G.C_Texture = saved
        assert(okOn, case.name .. ": on call raised: " .. tostring(resOn))
        assert(okOff, case.name .. ": off call raised: " .. tostring(resOff))
        assert_eq(resOn, false, case.name .. ": on returns false")
        assert_eq(button.createTextureCalls, 0, case.name .. ": nothing created")
        assert_eq(button.mehloStash, nil, case.name .. ": no glow stored")
        assert_eq(resOff, false, case.name .. ": off with nothing created returns false")
    end
end

function tests.StashLinesGuards(_, assert_eq)
    local saved = ns.Stash
    ns.Stash = nil
    local noStash = safe(UI.StashLines, "guid-a", 1)
    ns.Stash = { Lines = function() error("boom") end }
    local raisingLines = safe(UI.StashLines, "guid-a", 1)
    ns.Stash = { Lines = function() return "junk" end }
    local stringLines = safe(UI.StashLines, "guid-a", 1)
    local nilGuid = safe(UI.StashLines, nil, 1)
    ns.Stash = { Lines = function(guid, slot)
        return { { text = "L", r = 1, g = 0, b = 0 } }
    end }
    local good = safe(UI.StashLines, "guid-a", 1)
    ns.Stash = saved
    assert_eq(type(noStash), "table", "no stash, an empty table")
    assert_eq(#noStash, 0, "no stash, no lines")
    assert_eq(type(raisingLines), "table", "a raising Lines degrades to a table")
    assert_eq(#raisingLines, 0, "a raising Lines, no lines")
    assert_eq(type(stringLines), "table", "a string result is replaced")
    assert_eq(#stringLines, 0, "a string result, no lines")
    assert_eq(type(nilGuid), "table", "a nil guid, an empty table")
    assert_eq(#nilGuid, 0, "a nil guid, no lines")
    assert_eq(type(good), "table", "a good Lines returns its table")
    assert_eq(good[1].text, "L", "the line comes through")
    assert_eq(good[1].r, 1, "the red channel comes through")
    assert_eq(good[1].g, 0, "the green channel comes through")
    assert_eq(good[1].b, 0, "the blue channel comes through")
end

function tests.AddStashLinesAddsInOrder(_, assert_eq)
    local saved = ns.Stash
    local added = {}
    local tooltip = {
        AddLine = function(_, text, r, g, b)
            added[#added + 1] = { text = text, r = r, g = g, b = b }
        end,
    }
    ns.Stash = { Lines = function()
        return {
            { text = "first", r = 1, g = 0, b = 0 },
            { text = "second", r = 0, g = 1, b = 0 },
        }
    end }
    local okTwo, countTwo = pcall(UI.AddStashLines, tooltip, "guid-a", 1)
    ns.Stash = { Lines = function() return {} end }
    local okZero, countZero = pcall(UI.AddStashLines, tooltip, "guid-a", 1)
    ns.Stash = saved
    assert(okTwo, countTwo)
    assert(okZero, countZero)
    assert_eq(countTwo, 2, "two lines, two added")
    assert_eq(#added, 2, "two AddLine calls")
    assert_eq(added[1].text, "first", "the first line first")
    assert_eq(added[1].r, 1, "the first line's red")
    assert_eq(added[1].g, 0, "the first line's green")
    assert_eq(added[1].b, 0, "the first line's blue")
    assert_eq(added[2].text, "second", "the second line second")
    assert_eq(added[2].r, 0, "the second line's red")
    assert_eq(added[2].g, 1, "the second line's green")
    assert_eq(added[2].b, 0, "the second line's blue")
    assert_eq(countZero, 0, "no lines, zero added")
end

return tests
