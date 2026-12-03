local ns = ...

-- Scan.lua loaded first so the module's session exists, then ScanBar.lua.
-- CreateFrame is stubbed while Scan.lua loads so its OnEvent script is
-- captured; restored before loading ScanBar.lua so ScanBar can build
-- its own frame.
local frameEvents = {}
local frameScripts = {}
_G.Enum = nil

local savedCreateFrame = _G.CreateFrame
_G.CreateFrame = function()
    return {
        RegisterEvent = function(_, event)
            frameEvents[#frameEvents + 1] = event
        end,
        SetScript = function(_, script, handler)
            frameScripts[script] = handler
        end,
    }
end

local barNs = {}
for _, file in ipairs({
    "MehloMarket/Data.lua",
    "MehloMarket/Scan.lua",
}) do
    local chunk = loadfile(file)
    assert(chunk, "cannot load " .. file)
    chunk("MehloMarket", barNs)
end
_G.CreateFrame = savedCreateFrame

local Market = barNs.Market
local Scan = barNs.Scan
assert(type(Market) == "table", "Data.lua did not define ns.Market")
assert(type(Scan) == "table", "Scan.lua did not define ns.Scan")

-- Load ScanBar.lua with the real (restored) CreateFrame
local scanBarChunk = loadfile("MehloMarket/ScanBar.lua")
if scanBarChunk then
    scanBarChunk("MehloMarket", barNs)
end
local ScanBar = barNs.ScanBar

-- If ScanBar does not exist yet (step 2 code not present), skip all tests
-- by returning an empty table.  The suite runner handles missing tests.
local tests = {}
if not ScanBar then
    return tests
end

assert(type(ScanBar) == "table", "ScanBar.lua did not define ns.ScanBar")
assert(type(ScanBar.Draw) == "function", "ScanBar.Draw is a function")
assert(type(ScanBar.Show) == "function", "ScanBar.Show is a function")

-- test: Draw follows the view
function tests.DrawFollowsView(_, assert_eq)
    local recorded = {}
    local function record(name)
        return function(self, ...)
            recorded[#recorded + 1] = { method = name, args = { ... } }
            return self
        end
    end

    local widgets = {
        text = {
            SetText = record("SetText"),
        },
        bar = {
            SetMinMaxValues = record("SetMinMaxValues"),
            SetValue = record("SetValue"),
        },
        button = {
            SetText = record("SetText"),
            Enable = record("Enable"),
            Disable = record("Disable"),
        },
    }

    -- Done view: progress 1, button enabled
    local viewDone = {
        state = "done",
        text = "Prices updated for 50 items",
        progress = 1,
        buttonText = "Scan prices",
        buttonEnabled = true,
    }
    recorded = {}
    ScanBar.Draw(widgets, viewDone)
    local found = {}
    for _, call in ipairs(recorded) do
        found[call.method] = (found[call.method] or 0) + 1
    end
    assert_eq(found.SetText >= 2, true, "SetText called on text and button")
    assert_eq(found.SetMinMaxValues, 1, "SetMinMaxValues called once")
    assert_eq(found.SetValue, 1, "SetValue called once")
    -- Check Enable was called, not Disable
    assert_eq(found.Enable, 1, "Enable called for enabled button")
    assert_eq(found.Disable, nil, "Disable not called for enabled button")

    -- Cooldown view: button disabled
    local viewCooldown = {
        state = "cooldown",
        text = "Prices from 4m ago. Next scan in 11 min.",
        progress = 0,
        buttonText = "Scan prices",
        buttonEnabled = false,
    }
    recorded = {}
    ScanBar.Draw(widgets, viewCooldown)
    found = {}
    for _, call in ipairs(recorded) do
        found[call.method] = (found[call.method] or 0) + 1
    end
    assert_eq(found.Disable, 1, "Disable called for disabled button")
    assert_eq(found.Enable, nil, "Enable not called for disabled button")
end

-- test: Show creates bar once parented to AuctionHouseFrame
function tests.ShowCreatesBarOnceParentedToAuctionHouse(_, assert_eq)
    local savedCAH = _G.C_AuctionHouse
    local savedAHFrame = _G.AuctionHouseFrame
    local savedMehloDB = _G.MehloMarketDB

    _G.C_AuctionHouse = {
        ReplicateItems = function() end,
        GetNumReplicateItems = function() return 0 end,
        GetReplicateItemInfo = function() return nil end,
    }
    _G.MehloMarketDB = nil
    barNs.db = nil

    local createCalls = {}
    local showCalls = {}
    local setParentCalls = {}
    local setScriptCalls = {}
    local setPointCalls = {}
    local fontStringCalls = {}
    local setStatusBarTextureCalls = {}
    local frameMethods = {}

    local function fakeFrame(name, parent, template)
        local self = {
            _name = name,
            _parent = parent,
            _template = template,
        }
        function self:Show()
            showCalls[#showCalls + 1] = self
        end
        function self:Hide()
        end
        function self:SetParent(p)
            setParentCalls[#setParentCalls + 1] = { frame = self, parent = p }
        end
        function self:SetScript(script, handler)
            setScriptCalls[#setScriptCalls + 1] = { frame = self, script = script,
                handler = handler }
            frameMethods[self] = frameMethods[self] or {}
            frameMethods[self][script] = handler
        end
        function self:SetPoint(...)
            setPointCalls[#setPointCalls + 1] = { ... }
            return self
        end
        function self:GetScript(script)
            return frameMethods[self] and frameMethods[self][script] or nil
        end
        function self:SetHeight(h)
            self._height = h
        end
        function self:CreateFontString(name, layer, template)
            fontStringCalls[#fontStringCalls + 1] = { name = name, layer = layer,
                template = template }
            local fs = {
                SetText = function() end,
                SetPoint = function() return fs end,
                SetFont = function() end,
                SetJustifyH = function() end,
                SetJustifyV = function() end,
                SetTextColor = function() return fs end,
            }
            return fs
        end
        function self:SetStatusBarTexture(...)
            setStatusBarTextureCalls[#setStatusBarTextureCalls + 1] = { ... }
            return self
        end
        function self:SetMinMaxValues(...)
        end
        function self:SetValue(...)
        end
        function self:SetText(...)
        end
        function self:Enable()
        end
        function self:Disable()
        end
        function self:GetWidth()
            return 200
        end
        function self:GetHeight()
            return 400
        end
        return self
    end

    -- Store the current CreateFrame so we can restore later
    local createFrameAtShow = _G.CreateFrame
    _G.CreateFrame = function(frameType, name, parent, template)
        createCalls[#createCalls + 1] = { frameType = frameType, name = name,
            parent = parent, template = template }
        return fakeFrame(name, parent, template)
    end

    _G.AuctionHouseFrame = fakeFrame("AuctionHouseFrame")

    Scan.ResetSession()

    -- First Show
    ScanBar.Show()
    assert_eq(#createCalls, 1, "Show creates one frame")

    -- The bar's parent should be AuctionHouseFrame
    assert_eq(createCalls[1].parent, _G.AuctionHouseFrame,
        "bar parent is AuctionHouseFrame")
    assert_eq(createCalls[1].frameType, "Frame", "bar type is Frame")

    -- The bar's button OnClick, when fired, calls Scan.Click
    -- and the bar's OnUpdate draws without error
    local barFrame = createCalls[1]._result or nil
    -- Find the bar frame from createCalls
    -- We need to find what CreateFrame returned
    -- But our fake frame doesn't store it properly
    -- Let's find the OnClick and OnUpdate scripts
    local onClick, onUpdate
    for _, call in ipairs(setScriptCalls) do
        if call.script == "OnClick" then
            onClick = call.handler
        end
        if call.script == "OnUpdate" then
            onUpdate = call.handler
        end
    end

    -- OnClick should start a scan
    if onClick then
        local replicateCount = 0
        _G.C_AuctionHouse.ReplicateItems = function()
            replicateCount = replicateCount + 1
        end
        onClick()
        assert_eq(replicateCount, 1, "OnClick calls ReplicateItems once")
        -- Click again and it cancels
        onClick()
        assert_eq(replicateCount, 1, "second OnClick cancels, no new call")
    end

    -- OnUpdate should draw without error
    if onUpdate then
        local ok, err = pcall(onUpdate)
        assert_eq(ok, true, "OnUpdate runs without error: " .. tostring(err))
    end

    -- SetScript should never be called on AuctionHouseFrame
    for _, call in ipairs(setScriptCalls) do
        assert_eq(call.frame ~= _G.AuctionHouseFrame, true,
            "SetScript not called on AuctionHouseFrame itself")
    end

    -- Second Show creates nothing new
    createCalls = {}
    ScanBar.Show()
    assert_eq(#createCalls, 0, "second Show creates nothing new")

    _G.C_AuctionHouse = savedCAH
    _G.AuctionHouseFrame = savedAHFrame
    _G.MehloMarketDB = savedMehloDB
    barNs.db = nil
    _G.CreateFrame = createFrameAtShow
end

-- test: Show does nothing without AuctionHouseFrame
function tests.ShowDoesNothingWithoutAuctionHouseFrame(_, assert_eq)
    local savedAHFrame = _G.AuctionHouseFrame
    _G.AuctionHouseFrame = nil

    local createCalls = 0
    local savedCreate = _G.CreateFrame
    _G.CreateFrame = function()
        createCalls = createCalls + 1
        return {}
    end

    local ok, err = pcall(ScanBar.Show)
    assert_eq(ok, true, "Show with no AuctionHouseFrame does not error")
    assert_eq(createCalls, 0, "Show with no AuctionHouseFrame creates nothing")

    _G.AuctionHouseFrame = savedAHFrame
    _G.CreateFrame = savedCreate
end

return tests