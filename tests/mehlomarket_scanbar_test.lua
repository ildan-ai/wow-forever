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
assert(scanBarChunk, "cannot load MehloMarket/ScanBar.lua")
scanBarChunk("MehloMarket", barNs)
local ScanBar = barNs.ScanBar

assert(ScanBar, "ScanBar.lua did not define ns.ScanBar")
assert(type(ScanBar) == "table", "ScanBar.lua did not define ns.ScanBar")
assert(type(ScanBar.Draw) == "function", "ScanBar.Draw is a function")
assert(type(ScanBar.Show) == "function", "ScanBar.Show is a function")

local tests = {}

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
    local savedCreateFrame = _G.CreateFrame
    local savedTime = _G.time

    _G.C_AuctionHouse = {
        ReplicateItems = function() end,
        GetNumReplicateItems = function() return 0 end,
        GetReplicateItemInfo = function() return nil end,
    }
    _G.time = function() return 500 end
    _G.MehloMarketDB = nil
    barNs.db = nil

    local createdFrames = {}
    local setScriptCalls = {}

    -- AuctionHouseFrame is only used as a parent/anchor; no methods
    -- should be called on it.  An empty table errors on any call.
    _G.AuctionHouseFrame = {}

    _G.CreateFrame = function(frameType, name, parent, template)
        local self = {
            frameType = frameType,
            name = name,
            parent = parent,
            template = template,
            _children = {},
        }
        createdFrames[#createdFrames + 1] = self
        self.SetScript = function(_, script, handler)
            setScriptCalls[#setScriptCalls + 1] = { frame = self, script = script,
                handler = handler }
            self[script] = handler
        end
        self.SetWidth = function() end
        self.SetPoint = function() return self end
        self.Show = function() end
        self.Hide = function() end
        self.SetParent = function(p) self._parentSet = p; return self end
        self.CreateFontString = function(_, n, l, t)
            local fs = {
                SetText = function() end,
                SetPoint = function() return fs end,
                SetFont = function() end,
                SetWidth = function() end,
                SetJustifyH = function() end,
                SetJustifyV = function() end,
                SetTextColor = function() return fs end,
            }
            return fs
        end
        self.SetStatusBarTexture = function() return self end
        self.SetMinMaxValues = function() end
        self.SetValue = function() end
        self.SetText = function() end
        self.Enable = function() end
        self.Disable = function() end
        self.GetWidth = function() return 200 end
        self.GetHeight = function() return 400 end
        self.SetHeight = function() end
        self.GetScript = function(script) return self[script] end
        return self
    end

    Scan.ResetSession()

    -- First Show
    local ok, err = pcall(ScanBar.Show)
    assert_eq(ok, true, "first Show does not error: " .. tostring(err))

    -- Find frames created by Show: one Frame parented to AuctionHouseFrame,
    -- one StatusBar and one Button with the bar frame or a child as parent.
    local frameCount = 0
    local statusBarCount = 0
    local buttonCount = 0
    local barFrame = nil
    local buttonFrame = nil
    for _, f in ipairs(createdFrames) do
        if f.frameType == "Frame" and f.parent == _G.AuctionHouseFrame then
            frameCount = frameCount + 1
            barFrame = f
        elseif f.frameType == "StatusBar" then
            statusBarCount = statusBarCount + 1
        elseif f.frameType == "Button" then
            buttonCount = buttonCount + 1
            buttonFrame = f
        end
    end
    assert_eq(frameCount, 1, "exactly one Frame with parent AuctionHouseFrame")
    assert_eq(statusBarCount, 1, "exactly one StatusBar created")
    assert_eq(buttonCount, 1, "exactly one Button created")
    assert_eq(#createdFrames, 3, "total of 3 frames created")

    -- Button OnClick is set on the button frame, OnUpdate on the bar frame
    local onClick = buttonFrame and buttonFrame.OnClick or nil
    local onUpdate = barFrame and barFrame.OnUpdate or nil
    assert_eq(type(onClick), "function", "button frame has an OnClick function")
    assert_eq(type(onUpdate), "function", "bar frame has an OnUpdate function")

    -- Reset the module session so Click() starts fresh
    Scan.ResetSession()
    -- Restore saved stubs before Click wrapper uses them
    assert_eq(Scan.session.phase, "idle", "session starts idle")

    -- Fire OnClick: should call ReplicateItems once
    local replicateCount = 0
    _G.C_AuctionHouse.ReplicateItems = function()
        replicateCount = replicateCount + 1
    end
    local okClick, errClick = pcall(onClick)
    assert_eq(okClick, true, "OnClick does not error: " .. tostring(errClick))
    assert_eq(replicateCount, 1, "OnClick calls ReplicateItems once")
    -- Second click cancels (phase is now waiting)
    okClick, errClick = pcall(onClick)
    assert_eq(okClick, true, "second OnClick does not error: " .. tostring(errClick))
    assert_eq(replicateCount, 1, "second OnClick cancels, no new ReplicateItems call")

    -- Fire OnUpdate with a view built from the real session
    -- Set up db so Tick can run
    barNs.db = Market.EnsureDB(nil)
    _G.MehloMarketDB = barNs.db
    barNs.db.replicateRequested = 500
    local okUpdate, errUpdate = pcall(onUpdate)
    assert_eq(okUpdate, true, "OnUpdate runs without error: " .. tostring(errUpdate))

    -- SetScript, HookScript, SetParent must never be called on AuctionHouseFrame
    for _, call in ipairs(setScriptCalls) do
        assert_eq(call.frame ~= _G.AuctionHouseFrame, true,
            "SetScript not called on AuctionHouseFrame frame")
    end

    -- Verify no method was called on AuctionHouseFrame at all
    local ahMethodsCalled = {}
    for k, _ in pairs(_G.AuctionHouseFrame) do
        ahMethodsCalled[#ahMethodsCalled + 1] = k
    end
    assert_eq(#ahMethodsCalled, 0,
        "no methods called on AuctionHouseFrame: " .. table.concat(ahMethodsCalled, ","))

    -- Second Show creates nothing new
    createdFrames = {}
    setScriptCalls = {}
    local ok2, err2 = pcall(ScanBar.Show)
    assert_eq(ok2, true, "second Show does not error: " .. tostring(err2))
    assert_eq(#createdFrames, 0, "second Show creates no new frames")

    pcall(function()
        _G.time = savedTime
        _G.C_AuctionHouse = savedCAH
        _G.AuctionHouseFrame = savedAHFrame
        _G.MehloMarketDB = savedMehloDB
        barNs.db = nil
        _G.CreateFrame = savedCreateFrame
    end)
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

    pcall(function()
        _G.AuctionHouseFrame = savedAHFrame
        _G.CreateFrame = savedCreate
    end)
end

-- test: TopOffset with both numbers computes -2 minus the gap
function tests.TopOffsetTabBelowFrameBy28(_, assert_eq)
    local result = ScanBar.TopOffset(546, 518)
    assert_eq(result, -30, "TopOffset(546, 518) = -2 - (546 - 518) = -30, got " .. tostring(result))
end

-- test: TopOffset with missing numbers returns -32
function tests.TopOffsetMissingNumbers(_, assert_eq)
    local r1 = ScanBar.TopOffset(nil, nil)
    assert_eq(r1, -32, "TopOffset(nil, nil) = -32, got " .. tostring(r1))
    local r2 = ScanBar.TopOffset(546, nil)
    assert_eq(r2, -32, "TopOffset(546, nil) = -32, got " .. tostring(r2))
    local r3 = ScanBar.TopOffset(nil, 518)
    assert_eq(r3, -32, "TopOffset(nil, 518) = -32, got " .. tostring(r3))
end

-- test: BusyValue stays within 0..1
function tests.BusyValueStaysInBounds(_, assert_eq)
    local samples = { 0, 0.25, 0.5, 0.75, 1, 1.25, 1.5, 1.75, 2, 3, 5.3, 10.9 }
    for _, s in ipairs(samples) do
        local v = ScanBar.BusyValue(s)
        assert_eq(v >= 0, true, "BusyValue(" .. s .. ") = " .. v .. " must be >= 0")
        assert_eq(v <= 1, true, "BusyValue(" .. s .. ") = " .. v .. " must be <= 1")
    end
end

-- test: BusyValue differs between two elapsed times inside one period
function tests.BusyValueDiffersInsidePeriod(_, assert_eq)
    local v0 = ScanBar.BusyValue(0)
    local v1 = ScanBar.BusyValue(1)
    assert_eq(v0 ~= v1, true,
        "BusyValue differs: 0->" .. v0 .. " and 1->" .. v1 .. " should differ")
    -- The period is 2 seconds, so 0 and 2 are the same point in the cycle
    local v2 = ScanBar.BusyValue(2)
    assert_eq(v2, v0,
        "BusyValue wraps at period boundary: 0->" .. v0 .. ", 2->" .. v2)
end

-- test: Draw uses BusyValue only for waiting state; reading still sets view.progress.
-- The existing fakes in ShowCreatesBarOnceParentedToAuctionHouse do not record
-- SetPoint calls, so a test of the anchor offset when AuctionHouseFrameBuyTab
-- exists cannot check the SetPoint arguments there; a dedicated test below
-- provides its own recording fakes.
function tests.DrawWaitingUsesBusyValueReadingUsesProgress(_, assert_eq)
    local recorded = {}
    local function record(name)
        return function(self, ...)
            recorded[#recorded + 1] = { method = name, args = { ... } }
            return self
        end
    end

    local widgets = {
        text = { SetText = record("SetText") },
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

    -- Waiting view: progress is 0, but BusyValue(elapsed=0.5) should give ~0.5
    local viewWaiting = {
        state = "waiting",
        text = "Waiting for the price list (0:30)",
        progress = 0,
        elapsed = 0.5,
        buttonText = "Cancel",
        buttonEnabled = true,
    }
    recorded = {}
    ScanBar.Draw(widgets, viewWaiting)
    local waitingValue = nil
    for _, call in ipairs(recorded) do
        if call.method == "SetValue" then
            waitingValue = call.args[1]
        end
    end
    assert_eq(waitingValue ~= nil, true, "SetValue called for waiting view")
    assert_eq(waitingValue > 0, true,
        "SetValue called with > 0 (" .. tostring(waitingValue) .. ") for waiting state")
    assert_eq(waitingValue < 1, true,
        "SetValue called with < 1 (" .. tostring(waitingValue) .. ") for waiting state")

    -- Reading view: must use view.progress directly (0.75 -> 0.75)
    local viewReading = {
        state = "reading",
        text = "Reading prices 384 of 512",
        progress = 0.75,
        buttonText = "Cancel",
        buttonEnabled = true,
    }
    recorded = {}
    ScanBar.Draw(widgets, viewReading)
    local readingValue = nil
    for _, call in ipairs(recorded) do
        if call.method == "SetValue" then
            readingValue = call.args[1]
        end
    end
    assert_eq(readingValue ~= nil, true, "SetValue called for reading view")
    assert_eq(readingValue, 0.75,
        "SetValue uses view.progress (0.75) for reading state, got " .. tostring(readingValue))
end

-- Re-load ScanBar.lua into a fresh table so the bar closure starts nil.
-- Used by tests that call Show and need to observe the initial creation.
local function freshScanBar()
    local freshNs = {}
    for k, v in pairs(barNs) do
        freshNs[k] = v
    end
    local chunk = loadfile("MehloMarket/ScanBar.lua")
    assert(chunk, "cannot reload MehloMarket/ScanBar.lua")
    chunk("MehloMarket", freshNs)
    return freshNs.ScanBar
end

-- test: Show anchors below the tab when AuctionHouseFrameBuyTab exists
function tests.ShowAnchorsBelowTab(_, assert_eq)
    local savedAHFrame = _G.AuctionHouseFrame
    local savedBuyTab = _G.AuctionHouseFrameBuyTab
    local savedCreateFrame = _G.CreateFrame
    local FreshScanBar = freshScanBar()

    -- Set up AuctionHouseFrame with a GetBottom returning a number
    _G.AuctionHouseFrame = {
        GetBottom = function() return 546 end,
    }

    -- Set up AuctionHouseFrameBuyTab with a GetBottom returning a number
    -- that is 28 units below the frame (518 vs 546)
    _G.AuctionHouseFrameBuyTab = {
        GetBottom = function() return 518 end,
    }

    local setPointCalls = {}
    local createdFrames = {}

    _G.CreateFrame = function(frameType, name, parent, template)
        local self = {
            frameType = frameType,
            name = name,
            parent = parent,
            template = template,
        }
        createdFrames[#createdFrames + 1] = self
        self.SetScript = function() end
        self.SetWidth = function() end
        self.SetPoint = function(_, point, relativeTo, relativePoint, x, y)
            setPointCalls[#setPointCalls + 1] = {
                frame = self,
                point = point,
                relativeTo = relativeTo,
                relativePoint = relativePoint,
                x = x,
                y = y,
            }
            return self
        end
        self.Show = function() end
        self.Hide = function() end
        self.SetHeight = function() end
        self.CreateFontString = function(_, n, l, t)
            return {
                SetText = function() end,
                SetPoint = function() return self end,
                SetWidth = function() end,
                SetJustifyH = function() end,
            }
        end
        self.SetStatusBarTexture = function() return self end
        self.SetMinMaxValues = function() end
        self.SetValue = function() end
        self.Enable = function() end
        self.Disable = function() end
        self.GetWidth = function() return 200 end
        self.GetHeight = function() return 400 end
        return self
    end

    local ok, err = pcall(FreshScanBar.Show)
    assert_eq(ok, true, "Show with AuctionHouseFrameBuyTab does not error: " .. tostring(err))

    -- Find the bar frame's SetPoint calls
    local barSetPoints = {}
    for _, call in ipairs(setPointCalls) do
        if call.point == "TOPLEFT" or call.point == "TOPRIGHT" then
            local idx = #barSetPoints + 1
            barSetPoints[idx] = call
        end
    end

    -- Both TOPLEFT and TOPRIGHT should use the computed offset of -30
    assert_eq(#barSetPoints, 2,
        "expected 2 SetPoint calls (TOPLEFT, TOPRIGHT), got " .. #barSetPoints)
    for _, sp in ipairs(barSetPoints) do
        assert_eq(sp.y, -30,
            sp.point .. " y offset should be -30 (computed from tabs), got " .. tostring(sp.y))
        assert_eq(sp.x, 0, sp.point .. " x offset should be 0, got " .. tostring(sp.x))
    end

    pcall(function()
        _G.AuctionHouseFrame = savedAHFrame
        _G.AuctionHouseFrameBuyTab = savedBuyTab
        _G.CreateFrame = savedCreateFrame
    end)
end

-- test: Show uses default -2 when AuctionHouseFrameBuyTab is missing
function tests.ShowUsesDefaultOffsetWithoutTab(_, assert_eq)
    local savedAHFrame = _G.AuctionHouseFrame
    local savedBuyTab = _G.AuctionHouseFrameBuyTab
    local savedCreateFrame = _G.CreateFrame
    local FreshScanBar = freshScanBar()

    _G.AuctionHouseFrame = {
        GetBottom = function() return 546 end,
    }
    _G.AuctionHouseFrameBuyTab = nil

    local setPointCalls = {}
    local createdFrames = {}

    _G.CreateFrame = function(frameType, name, parent, template)
        local self = {
            frameType = frameType,
            name = name,
            parent = parent,
            template = template,
        }
        createdFrames[#createdFrames + 1] = self
        self.SetScript = function() end
        self.SetWidth = function() end
        self.SetPoint = function(_, point, relativeTo, relativePoint, x, y)
            setPointCalls[#setPointCalls + 1] = {
                frame = self, point = point,
                relativeTo = relativeTo, relativePoint = relativePoint,
                x = x, y = y,
            }
            return self
        end
        self.Show = function() end
        self.Hide = function() end
        self.SetHeight = function() end
        self.CreateFontString = function(_, n, l, t)
            return {
                SetText = function() end,
                SetPoint = function() return self end,
                SetWidth = function() end,
                SetJustifyH = function() end,
            }
        end
        self.SetStatusBarTexture = function() end
        self.SetMinMaxValues = function() end
        self.SetValue = function() end
        self.Enable = function() end
        self.Disable = function() end
        self.GetWidth = function() return 200 end
        self.GetHeight = function() return 400 end
        return self
    end

    local ok, err = pcall(FreshScanBar.Show)
    assert_eq(ok, true, "Show without buy tab does not error: " .. tostring(err))

    local barSetPoints = {}
    for _, call in ipairs(setPointCalls) do
        if call.point == "TOPLEFT" or call.point == "TOPRIGHT" then
            barSetPoints[#barSetPoints + 1] = call
        end
    end
    assert_eq(#barSetPoints, 2, "expected 2 SetPoint calls, got " .. #barSetPoints)
    for _, sp in ipairs(barSetPoints) do
        assert_eq(sp.y, -2,
            sp.point .. " y offset should be -2 (default), got " .. tostring(sp.y))
    end

    pcall(function()
        _G.AuctionHouseFrame = savedAHFrame
        _G.AuctionHouseFrameBuyTab = savedBuyTab
        _G.CreateFrame = savedCreateFrame
    end)
end

return tests