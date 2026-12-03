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

-- Helper: create recording widgets for Draw tests, with an optional
-- set of methods per widget.  The cancel widget defaults to Show/Hide.
local function recordingWidgets(overrides)
    local function record(name)
        return function(self, ...)
            self._calls = self._calls or {}
            self._calls[#self._calls + 1] = { method = name, args = { ... } }
            return self
        end
    end

    local function makeWidget(methods)
        local w = { _calls = {} }
        for _, m in ipairs(methods or {}) do
            w[m] = record(m)
        end
        return w
    end

    local defaults = overrides or {}
    return {
        text = defaults.text or makeWidget({ "SetText" }),
        bar = defaults.bar or makeWidget({ "SetMinMaxValues", "SetValue" }),
        button = defaults.button or makeWidget({ "SetText", "Enable", "Disable" }),
        cancel = defaults.cancel or makeWidget({ "Show", "Hide" }),
    }
end

-- Return the recorded calls for a widget
local function calls(w)
    return w._calls or {}
end

-- Return the number of times a method was called on a widget
local function callCount(w, method)
    local n = 0
    for _, c in ipairs(calls(w)) do
        if c.method == method then
            n = n + 1
        end
    end
    return n
end

-- Return the argument of the first call to a method on a widget
local function firstCallArg(w, method)
    for _, c in ipairs(calls(w)) do
        if c.method == method then
            return c.args[1]
        end
    end
    return nil
end

-- test: Draw follows the view
function tests.DrawFollowsView(_, assert_eq)
    local widgets = recordingWidgets()

    -- Done view: progress 1, button enabled, not scanning
    local viewDone = {
        state = "done",
        text = "Prices updated for 50 items",
        progress = 1,
        buttonText = "Scan prices",
        buttonEnabled = true,
    }
    ScanBar.Draw(widgets, viewDone)

    -- SetText called on text and button
    assert_eq(callCount(widgets.text, "SetText"), 1, "text SetText called once")
    assert_eq(callCount(widgets.button, "SetText"), 1, "button SetText called once")
    assert_eq(callCount(widgets.bar, "SetMinMaxValues"), 1, "SetMinMaxValues called once")
    assert_eq(callCount(widgets.bar, "SetValue"), 1, "SetValue called once")
    assert_eq(callCount(widgets.button, "Enable"), 1, "Enable called for enabled button")
    assert_eq(callCount(widgets.button, "Disable"), 0, "Disable not called for enabled button")
    -- Cancel hidden when not scanning
    assert_eq(callCount(widgets.cancel, "Hide"), 1, "cancel Hide called when not scanning")
    assert_eq(callCount(widgets.cancel, "Show"), 0, "cancel Show not called when not scanning")

    -- Cooldown view: button disabled, not scanning
    local widgets2 = recordingWidgets()
    local viewCooldown = {
        state = "cooldown",
        text = "Prices from 4m ago. Next scan in 11 min.",
        progress = 0,
        buttonText = "Scan prices",
        buttonEnabled = false,
    }
    ScanBar.Draw(widgets2, viewCooldown)
    assert_eq(callCount(widgets2.button, "Disable"), 1, "Disable called for disabled button")
    assert_eq(callCount(widgets2.button, "Enable"), 0, "Enable not called for disabled button")
    assert_eq(callCount(widgets2.cancel, "Hide"), 1, "cancel Hide called in cooldown")
    assert_eq(callCount(widgets2.cancel, "Show"), 0, "cancel Show not called in cooldown")
end

-- test: Draw button text is always "Scan prices" regardless of view field
function tests.DrawButtonTextAlwaysScanPrices(_, assert_eq)
    local widgets = recordingWidgets()
    local view = {
        state = "idle",
        text = "No prices yet",
        progress = 0,
        buttonText = "should be ignored",
        buttonEnabled = true,
    }
    ScanBar.Draw(widgets, view)
    assert_eq(firstCallArg(widgets.button, "SetText"), "Scan prices",
        "button SetText is always 'Scan prices'")
end

-- test: Draw disables button while waiting
function tests.DrawDisablesButtonWhileWaiting(_, assert_eq)
    local widgets = recordingWidgets()
    local view = {
        state = "waiting",
        text = "Waiting...",
        progress = 0,
        elapsed = 0.5,
        buttonText = "Cancel",
        buttonEnabled = true,
    }
    ScanBar.Draw(widgets, view)
    assert_eq(callCount(widgets.button, "Disable"), 1, "Disable called while waiting")
    assert_eq(callCount(widgets.button, "Enable"), 0, "Enable not called while waiting")
    assert_eq(callCount(widgets.cancel, "Show"), 1, "cancel shown while waiting")
    assert_eq(callCount(widgets.cancel, "Hide"), 0, "cancel not hidden while waiting")
end

-- test: Draw disables button while reading
function tests.DrawDisablesButtonWhileReading(_, assert_eq)
    local widgets = recordingWidgets()
    local view = {
        state = "reading",
        text = "Reading prices 128 of 512",
        progress = 0.25,
        buttonText = "Cancel",
        buttonEnabled = true,
    }
    ScanBar.Draw(widgets, view)
    assert_eq(callCount(widgets.button, "Disable"), 1, "Disable called while reading")
    assert_eq(callCount(widgets.button, "Enable"), 0, "Enable not called while reading")
    assert_eq(callCount(widgets.cancel, "Show"), 1, "cancel shown while reading")
    assert_eq(callCount(widgets.cancel, "Hide"), 0, "cancel not hidden while reading")
end

-- test: Draw enables button when idle and buttonEnabled is true
function tests.DrawEnablesButtonWhenIdleAndEnabled(_, assert_eq)
    local widgets = recordingWidgets()
    local view = {
        state = "idle",
        text = "No prices yet",
        progress = 0,
        buttonText = "Scan prices",
        buttonEnabled = true,
    }
    ScanBar.Draw(widgets, view)
    assert_eq(callCount(widgets.button, "Enable"), 1, "Enable called when idle and enabled")
    assert_eq(callCount(widgets.button, "Disable"), 0, "Disable not called when idle and enabled")
    assert_eq(callCount(widgets.cancel, "Hide"), 1, "cancel hidden when idle")
    assert_eq(callCount(widgets.cancel, "Show"), 0, "cancel not shown when idle")
end

-- test: Draw disables button in cooldown (buttonEnabled false)
function tests.DrawDisablesButtonInCooldown(_, assert_eq)
    local widgets = recordingWidgets()
    local view = {
        state = "cooldown",
        text = "Next scan in 5 min.",
        progress = 0,
        buttonText = "Scan prices",
        buttonEnabled = false,
    }
    ScanBar.Draw(widgets, view)
    assert_eq(callCount(widgets.button, "Disable"), 1, "Disable called in cooldown")
    assert_eq(callCount(widgets.button, "Enable"), 0, "Enable not called in cooldown")
    assert_eq(callCount(widgets.cancel, "Hide"), 1, "cancel hidden in cooldown")
end

-- test: Draw uses BusyValue for waiting, view.progress for reading
function tests.DrawWaitingUsesBusyValueReadingUsesProgress(_, assert_eq)
    local widgets = recordingWidgets()

    -- Waiting view: BusyValue(elapsed=0.5) should give ~0.5
    local viewWaiting = {
        state = "waiting",
        text = "Waiting for the price list (0:30)",
        progress = 0,
        elapsed = 0.5,
        buttonEnabled = true,
    }
    ScanBar.Draw(widgets, viewWaiting)
    local waitingValue = firstCallArg(widgets.bar, "SetValue")
    assert_eq(waitingValue ~= nil, true, "SetValue called for waiting view")
    assert_eq(waitingValue > 0, true,
        "SetValue called with > 0 (" .. tostring(waitingValue) .. ") for waiting state")
    assert_eq(waitingValue < 1, true,
        "SetValue called with < 1 (" .. tostring(waitingValue) .. ") for waiting state")

    -- Reading view: uses view.progress directly (0.75 -> 0.75)
    local widgets2 = recordingWidgets()
    local viewReading = {
        state = "reading",
        text = "Reading prices 384 of 512",
        progress = 0.75,
        buttonEnabled = true,
    }
    ScanBar.Draw(widgets2, viewReading)
    local readingValue = firstCallArg(widgets2.bar, "SetValue")
    assert_eq(readingValue ~= nil, true, "SetValue called for reading view")
    assert_eq(readingValue, 0.75,
        "SetValue uses view.progress (0.75) for reading state, got " .. tostring(readingValue))
end

-- test: Draw with a waiting view and fractional clock uses clock for BusyValue
function tests.DrawWithClockFractionalValuesReachBar(_, assert_eq)
    local function callForClock(c)
        local widgets = recordingWidgets()
        ScanBar.Draw(widgets, {
            state = "waiting",
            text = "waiting",
            progress = 0,
            elapsed = 0.5,
            buttonEnabled = true,
        }, c)
        return firstCallArg(widgets.bar, "SetValue")
    end

    -- clock 0.5 maps through BusyValue(0.5 % 2) = 0.5 (rising edge)
    local v1 = callForClock(0.5)
    assert_eq(v1, 0.5, "clock 0.5 sets bar to 0.5, got " .. tostring(v1))

    -- clock 1.5 maps through BusyValue(1.5 % 2 = 1.5, t > 1 -> 2 - 1.5)
    -- = 0.5 (falling edge)
    local v2 = callForClock(1.5)
    assert_eq(v2, 0.5, "clock 1.5 sets bar to 0.5, got " .. tostring(v2))

    -- clock 0.25 maps through BusyValue(0.25) = 0.25
    local v3 = callForClock(0.25)
    assert_eq(v3, 0.25, "clock 0.25 sets bar to 0.25, got " .. tostring(v3))
end

-- test: Draw with no clock keeps today's behaviour (BusyValue(view.elapsed))
function tests.DrawWithClockNoClockFallsBackToElapsed(_, assert_eq)
    local widgets = recordingWidgets()
    local view = {
        state = "waiting",
        text = "waiting",
        progress = 0,
        elapsed = 0.5,
        buttonEnabled = true,
    }
    ScanBar.Draw(widgets, view) -- no third argument
    local v = firstCallArg(widgets.bar, "SetValue")
    -- BusyValue(0.5) = 0.5 (rising edge, 0.5 < 1)
    assert_eq(v, 0.5, "no clock falls back to BusyValue(view.elapsed) = 0.5, got " .. tostring(v))
end

-- test: Draw with clock still uses view.progress for reading state
function tests.DrawWithClockReadingStillUsesProgress(_, assert_eq)
    local widgets = recordingWidgets()
    local view = {
        state = "reading",
        text = "reading",
        progress = 0.75,
        buttonEnabled = true,
    }
    ScanBar.Draw(widgets, view, 0.5) -- clock ignored for non-waiting
    local v = firstCallArg(widgets.bar, "SetValue")
    assert_eq(v, 0.75, "reading with clock uses view.progress 0.75, got " .. tostring(v))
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
        self.SetSize = function() end
        return self
    end

    Scan.ResetSession()

    -- First Show
    local ok, err = pcall(ScanBar.Show)
    assert_eq(ok, true, "first Show does not error: " .. tostring(err))

    -- Find frames created by Show: one Frame parented to AuctionHouseFrame,
    -- one StatusBar and two Buttons (scan + cancel) with the bar frame or a child as parent.
    local frameCount = 0
    local statusBarCount = 0
    local buttonCount = 0
    local closeButtonCount = 0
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
            if f.template == "UIPanelCloseButton" then
                closeButtonCount = closeButtonCount + 1
            end
        end
    end
    assert_eq(frameCount, 1, "exactly one Frame with parent AuctionHouseFrame")
    assert_eq(statusBarCount, 1, "exactly one StatusBar created")
    assert_eq(buttonCount, 2, "exactly two Buttons created (scan + cancel)")
    assert_eq(closeButtonCount, 1, "exactly one UIPanelCloseButton (cancel)")
    assert_eq(#createdFrames, 4, "total of 4 frames created")

    -- Button OnClick is set on the scan button frame, OnUpdate on the bar frame
    local onClick = buttonFrame and buttonFrame.OnClick or nil
    local onUpdate = barFrame and barFrame.OnUpdate or nil
    assert_eq(type(onClick), "function", "scan button frame has an OnClick function")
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

-- test: LastTab picks the last entry of frame.Tabs
function tests.LastTabPicksLastTabsEntry(_, assert_eq)
    local tab1 = { name = "Buy" }
    local tab2 = { name = "Sell" }
    local tab3 = { name = "Auctions" }
    local frame = { Tabs = { tab1, tab2, tab3 } }
    local result = ScanBar.LastTab(frame)
    assert_eq(result, tab3, "LastTab returns the last Tabs entry, got " .. tostring(result))
end

-- test: LastTab falls back to AuctionHouseFrameAuctionsTab when Tabs is empty
function tests.LastTabFallsBackToGlobal(_, assert_eq)
    local savedGlobal = _G.AuctionHouseFrameAuctionsTab
    local fakeTab = { name = "Auctions" }
    _G.AuctionHouseFrameAuctionsTab = fakeTab

    local frameEmpty = { Tabs = {} }
    local r1 = ScanBar.LastTab(frameEmpty)
    assert_eq(r1, fakeTab, "LastTab with empty Tabs returns the global tab")

    local frameNoTabs = {}
    local r2 = ScanBar.LastTab(frameNoTabs)
    assert_eq(r2, fakeTab, "LastTab without Tabs field returns the global tab")

    _G.AuctionHouseFrameAuctionsTab = savedGlobal
end

-- test: LastTab returns nil when neither Tabs nor global exists
function tests.LastTabReturnsNilWithNeither(_, assert_eq)
    local savedGlobal = _G.AuctionHouseFrameAuctionsTab
    _G.AuctionHouseFrameAuctionsTab = nil

    local frame = {}
    local result = ScanBar.LastTab(frame)
    assert_eq(result, nil, "LastTab returns nil when nothing exists, got " .. tostring(result))

    _G.AuctionHouseFrameAuctionsTab = savedGlobal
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

-- test: Show anchors beside the last tab when frame.Tabs has entries
function tests.ShowAnchorsBesideTab(_, assert_eq)
    local savedAHFrame = _G.AuctionHouseFrame
    local savedAHATab = _G.AuctionHouseFrameAuctionsTab
    local savedCreateFrame = _G.CreateFrame
    local FreshScanBar = freshScanBar()

    -- A fake tab with geometry
    local lastTab = {
        GetHeight = function() return 28 end,
        GetTop = function() return 580 end,
        GetBottom = function() return 552 end,
        GetRight = function() return 300 end,
    }

    _G.AuctionHouseFrame = {
        Tabs = { {}, {}, lastTab },
        GetBottom = function() return 546 end,
        GetRight = function() return 900 end,
    }
    _G.AuctionHouseFrameAuctionsTab = nil

    local setPointCalls = {}
    local createdFrames = {}
    local setHeightCalls = {}

    _G.CreateFrame = function(frameType, name, parent, template)
        local self = {
            frameType = frameType,
            name = name,
            parent = parent,
            template = template,
        }
        createdFrames[#createdFrames + 1] = self
        self.SetScript = function() end
        self.SetWidth = function(_, w) self.width = w end
        self.SetHeight = function(_, h) setHeightCalls[#setHeightCalls + 1] = { frame = self, h = h } end
        self.SetSize = function() end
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
        self.GetHeight = function() return 28 end
        return self
    end

    local ok, err = pcall(FreshScanBar.Show)
    assert_eq(ok, true, "Show with Tabs does not error: " .. tostring(err))

    -- Find the bar frame (the Frame parented to AuctionHouseFrame)
    local barFrame = nil
    for _, f in ipairs(createdFrames) do
        if f.frameType == "Frame" and f.parent == _G.AuctionHouseFrame then
            barFrame = f
            break
        end
    end
    assert_eq(barFrame ~= nil, true, "bar frame was created")

    -- Collect bar frame SetPoint calls
    local barPoints = {}
    for _, call in ipairs(setPointCalls) do
        if call.frame == barFrame then
            barPoints[#barPoints + 1] = call
        end
    end

    -- One SetPoint call: TOPLEFT to the last tab's TOPRIGHT + (4, 0).
    -- The width, not a second anchor, reaches the frame's right edge.
    assert_eq(#barPoints, 1,
        "expected 1 SetPoint call on bar frame, got " .. #barPoints)
    local topLeft = barPoints[1]
    assert_eq(topLeft.point, "TOPLEFT", "the anchor is TOPLEFT")
    assert_eq(topLeft.relativeTo, lastTab, "TOPLEFT anchors to lastTab")
    assert_eq(topLeft.relativePoint, "TOPRIGHT", "TOPLEFT uses TOPRIGHT of tab")
    assert_eq(topLeft.x, 4, "TOPLEFT x offset is 4")
    assert_eq(topLeft.y, 0, "TOPLEFT y offset is 0")
    assert_eq(barFrame.width, 596, "width runs from the tab (300) plus 4 to the frame edge (900)")

    -- Bar height should match tab height
    local barHeightCall = nil
    for _, sh in ipairs(setHeightCalls) do
        if sh.frame == barFrame then
            barHeightCall = sh
            break
        end
    end
    assert_eq(barHeightCall ~= nil, true, "SetHeight was called on bar frame")
    assert_eq(barHeightCall.h, 28, "bar height matches tab height (28)")

    pcall(function()
        _G.AuctionHouseFrame = savedAHFrame
        _G.AuctionHouseFrameAuctionsTab = savedAHATab
        _G.CreateFrame = savedCreateFrame
    end)
end

-- test: Show anchors below the tab when AuctionHouseFrameBuyTab exists and LastTab returns nil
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
        self.SetSize = function() end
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

-- test: Show uses default -2 when AuctionHouseFrameBuyTab is missing and LastTab returns nil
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
        self.SetSize = function() end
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

-- test: RowWidth spans from the tab's right edge plus the gap to the frame's right edge
function tests.RowWidthSpansToFrameEdge(_, assert_eq)
    assert_eq(ScanBar.RowWidth(900, 300), 596, "900 - 300 - 4")
    assert_eq(ScanBar.RowWidth(nil, 300), 400, "unknown frame edge")
    assert_eq(ScanBar.RowWidth(900, nil), 400, "unknown tab edge")
    assert_eq(ScanBar.RowWidth(300, 300), 400, "no room falls back")
end

-- test: Show passes GetTime() as clock to Draw via OnUpdate
function tests.ShowPassesGetTimeToDraw(_, assert_eq)
    local savedAHFrame = _G.AuctionHouseFrame
    local savedCreateFrame = _G.CreateFrame
    local savedGetTime = _G.GetTime
    local savedMehloDB = _G.MehloMarketDB
    local savedTime = _G.time
    local FreshScanBar = freshScanBar()

    _G.AuctionHouseFrame = {}

    local capturedDrawArgs = nil

    -- Replace Draw temporarily to capture the clock argument
    local realDraw = FreshScanBar.Draw
    FreshScanBar.Draw = function(widgets, view, clock)
        capturedDrawArgs = { widgets = widgets, view = view, clock = clock }
    end

    -- Stub GetTime to return a fractional value
    _G.GetTime = function() return 3.14159 end

    -- Set up DB and time so Scan.Tick() runs without error
    _G.time = function() return 500 end
    _G.MehloMarketDB = nil
    barNs.db = Market.EnsureDB(nil)
    _G.MehloMarketDB = barNs.db
    Scan.ResetSession()

    local createdFrames = {}
    _G.CreateFrame = function(frameType, name, parent, template)
        local self = {
            frameType = frameType,
            name = name,
            parent = parent,
            template = template,
        }
        createdFrames[#createdFrames + 1] = self
        self.SetScript = function(_, script, handler)
            self[script] = handler
        end
        self.SetWidth = function() end
        self.SetPoint = function() return self end
        self.Show = function() end
        self.Hide = function() end
        -- Need SetHeight for LastTab path
        self.SetHeight = function() end
        self.SetSize = function() end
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
        self.GetHeight = function() return 28 end
        self.GetScript = function() end
        return self
    end

    local ok, err = pcall(FreshScanBar.Show)
    assert_eq(ok, true, "Show does not error: " .. tostring(err))

    -- The OnUpdate handler was set on the bar frame. Find it and fire it.
    local onUpdate = nil
    for _, f in ipairs(createdFrames) do
        if f.frameType == "Frame" then
            onUpdate = f.OnUpdate
            break
        end
    end
    assert_eq(type(onUpdate), "function", "bar frame has OnUpdate handler")

    capturedDrawArgs = nil
    local okUpdate, errUpdate = pcall(onUpdate)
    assert_eq(okUpdate, true, "OnUpdate does not error: " .. tostring(errUpdate))

    assert_eq(capturedDrawArgs ~= nil, true, "Draw was called from OnUpdate")
    if capturedDrawArgs then
        assert_eq(capturedDrawArgs.clock, 3.14159,
            "Draw receives GetTime() = 3.14159 as clock, got " .. tostring(capturedDrawArgs.clock))
    end

    -- Restore Draw
    FreshScanBar.Draw = realDraw

    pcall(function()
        _G.AuctionHouseFrame = savedAHFrame
        _G.CreateFrame = savedCreateFrame
        _G.GetTime = savedGetTime
        _G.MehloMarketDB = savedMehloDB
        _G.time = savedTime
    end)
end

return tests
