-- Tests for MehloBags/BlizzardBags.lua. Each test loads the file into a
-- fresh ns with fake bag frames installed under their global names, so
-- the parking and cover code runs against plain tables. The fake bag
-- frames error on Show, Hide, SetParent and SetScript, because the addon
-- must never call those on a Blizzard bag frame.
local ns = ...
local tests = {}

-- Fake UIParent marker table the parked anchor is relative to.
local UIPARENT = { name = "UIParent" }

-- Fake frame standing in for a Blizzard bag frame. Point handling is
-- recorded as a list of { point, relativeTo, relativePoint, x, y }.
-- Show, Hide, SetParent and SetScript error: if the addon ever calls
-- them on a Blizzard bag frame, every test using these fakes fails.
local function makeFakeFrame(shown, points)
    local frame = {
        shown = shown,
        points = points or {},
    }
    function frame:IsShown() return self.shown end
    function frame:GetNumPoints() return #self.points end
    function frame:GetPoint(index)
        local point = self.points[index]
        return point[1], point[2], point[3], point[4], point[5]
    end
    function frame:ClearAllPoints() self.points = {} end
    function frame:SetPoint(point, relativeTo, relativePoint, x, y)
        -- A real frame adds one point; only ClearAllPoints empties the list.
        self.points[#self.points + 1] = { point, relativeTo, relativePoint, x, y }
    end
    function frame:Show() error("Show called on a Blizzard bag frame") end
    function frame:Hide() error("Hide called on a Blizzard bag frame") end
    function frame:SetParent() error("SetParent called on a Blizzard bag frame") end
    function frame:SetScript() error("SetScript called on a Blizzard bag frame") end
    return frame
end

local PARKED = { "TOPLEFT", UIPARENT, "TOPRIGHT", 100, 0 }

local function samePoints(actual, expected, assert_eq, message)
    assert_eq(#actual, #expected, message .. ": point count")
    for index = 1, #expected do
        for field = 1, 5 do
            assert_eq(actual[index][field], expected[index][field],
                message .. ": point " .. index .. " field " .. field)
        end
    end
end

-- Fake frame standing in for a bag bar button under a cover.
local function makeFakeBagButton()
    local button = { level = 10 }
    function button:GetFrameLevel() return self.level end
    return button
end

-- Fake cover frame the addon builds over a bag bar button.
local function makeFakeCover()
    local cover = {
        shown = nil,
        allPointsOn = nil,
        frameLevel = nil,
        clicks = nil,
        mouseMotion = nil,
        scripts = {},
    }
    function cover:SetAllPoints(other) cover.allPointsOn = other end
    function cover:SetFrameLevel(level) cover.frameLevel = level end
    function cover:RegisterForClicks(...) cover.clicks = { ... } end
    function cover:SetMouseMotionEnabled(value) cover.mouseMotion = value end
    function cover:SetScript(script, fn) cover.scripts[script] = fn end
    function cover:SetShown(value) cover.shown = value end
    return cover
end

-- Load BlizzardBags.lua into a fresh table with the fakes and globals it
-- touches installed, and restore every saved global afterwards. frames
-- maps the frame names the file looks up to fake frames; barButtons maps
-- the bag bar button names to fake buttons. Returns the fresh ns, the
-- hooked post-hook under its name, the covers the file built and the
-- recorded CreateFrame calls.
local function loadBags(frames, barButtons)
    -- The frame names the file parks, as a fixed list: nil values cannot
    -- be recovered from a table used as a map, so restore walks the list.
    local parkedNames = { "ContainerFrameCombinedBags", "ContainerFrame1",
                          "ContainerFrame2", "ContainerFrame3",
                          "ContainerFrame4", "ContainerFrame5",
                          "ContainerFrame6", "ContainerFrame7",
                          "MainMenuBarBackpackButton", "CharacterBag0Slot",
                          "CharacterBag1Slot", "CharacterBag2Slot",
                          "CharacterBag3Slot", "CharacterReagentBag0Slot",
                          "KeyRingButton" }
    local saved = {
        create = _G.CreateFrame,
        uiparent = _G.UIParent,
        hook = _G.hooksecurefunc,
        anchors = _G.UpdateContainerFrameAnchors,
        combat = _G.InCombatLockdown,
        shift = _G.IsShiftKeyDown,
        cursor = _G.GetCursorInfo,
        parkedValues = {},
    }
    for _, name in ipairs(parkedNames) do
        saved.parkedValues[name] = _G[name]
    end
    local restore = function()
        _G.CreateFrame = saved.create
        _G.UIParent = saved.uiparent
        _G.hooksecurefunc = saved.hook
        _G.UpdateContainerFrameAnchors = saved.anchors
        _G.InCombatLockdown = saved.combat
        _G.IsShiftKeyDown = saved.shift
        _G.GetCursorInfo = saved.cursor
        for _, name in ipairs(parkedNames) do
            _G[name] = saved.parkedValues[name]
        end
    end
    _G.UIParent = UIPARENT
    _G.InCombatLockdown = function() return false end
    _G.IsShiftKeyDown = function() return false end
    _G.GetCursorInfo = function() return nil end
    for name, frame in pairs(frames or {}) do
        _G[name] = frame
    end
    for name, button in pairs(barButtons or {}) do
        _G[name] = button
    end
    local hooks = {}
    _G.hooksecurefunc = function(name, fn)
        hooks[#hooks + 1] = { name = name, fn = fn }
    end
    _G.UpdateContainerFrameAnchors = function() end
    local createCalls = {}
    local covers = {}
    local eventFrame
    _G.CreateFrame = function(kind, name, parent)
        -- The event frame the file builds at load is not a cover: only
        -- Button creations are recorded, anything else gets a fake event
        -- frame that records its registrations and scripts.
        if kind ~= "Button" then
            eventFrame = { events = {}, scripts = {} }
            function eventFrame:RegisterEvent(event)
                eventFrame.events[#eventFrame.events + 1] = event
            end
            function eventFrame:SetScript(script, fn)
                eventFrame.scripts[script] = fn
            end
            return eventFrame
        end
        createCalls[#createCalls + 1] = { kind = kind, name = name, parent = parent }
        local cover = makeFakeCover()
        covers[#covers + 1] = cover
        return cover
    end
    local mine = {
        db = { settings = { replaceBags = true } },
        Secure = { Available = function() return true end },
    }
    local toggleCalls = 0
    mine.UI = { Toggle = function() toggleCalls = toggleCalls + 1 end }
    local chunk = loadfile("MehloBags/BlizzardBags.lua")
    assert(chunk, "cannot load MehloBags/BlizzardBags.lua")
    chunk("MehloBags", mine)
    mine.toggleCalls = function() return toggleCalls end
    mine.createCalls = function() return createCalls end
    mine.covers = covers
    mine.eventFrame = eventFrame
    mine.hooks = hooks
    mine.restore = restore
    return mine
end

-- Fake bag frames must error on the calls the addon must never make, so
-- every test above really proves those calls are absent.
function tests.FakeBagFramesErrorOnForbiddenCalls(ns, assert_eq)
    local frame = makeFakeFrame(true)
    for _, call in ipairs({ "Show", "Hide", "SetParent", "SetScript" }) do
        local ok = pcall(function() frame[call](frame) end)
        assert_eq(ok, false, call .. " must error on a fake bag frame")
    end
end

function tests.ParkingAShownFrameMovesItAndSavesPoints(ns, assert_eq)
    local real = {
        { "TOPLEFT", UIPARENT, "BOTTOMLEFT", 20, -20 },
        { "BOTTOMRIGHT", UIPARENT, "BOTTOMRIGHT", -10, 10 },
    }
    local frame = makeFakeFrame(true, real)
    local mine = loadBags({ ContainerFrame1 = frame })
    mine.BlizzardBags.Park("bank")
    assert_eq(mine.BlizzardBags.ParkedFor(), "bank", "the park reason is kept")
    samePoints(frame.points, { PARKED }, assert_eq, "a shown frame is moved")
    mine.BlizzardBags.Unpark("bank")
    samePoints(frame.points, real, assert_eq, "unparking restores every point")
    assert_eq(mine.BlizzardBags.ParkedFor(), nil, "the park reason is cleared")
    mine.restore()
end

function tests.HiddenFrameIsUntouched(ns, assert_eq)
    local real = { { "TOPLEFT", UIPARENT, "TOPLEFT", 5, -5 } }
    local frame = makeFakeFrame(false, real)
    local mine = loadBags({ ContainerFrame2 = frame })
    mine.BlizzardBags.Park("mail")
    samePoints(frame.points, real, assert_eq, "a hidden frame is not moved")
    mine.BlizzardBags.Unpark("mail")
    samePoints(frame.points, real, assert_eq, "a hidden frame stays untouched")
    mine.restore()
end

function tests.ThePostHookParksWhileParkedAndDoesNothingOtherwise(ns, assert_eq)
    local frame = makeFakeFrame(true, { { "TOPLEFT", UIPARENT, "TOPLEFT", 1, 2 } })
    local mine = loadBags({ ContainerFrame3 = frame })
    assert_eq(#mine.hooks, 1, "one secure hook installed")
    assert_eq(mine.hooks[1].name, "UpdateContainerFrameAnchors", "hook name")
    local postHook = mine.hooks[1].fn
    -- Not parked: the hook leaves the frame alone.
    postHook()
    samePoints(frame.points, { { "TOPLEFT", UIPARENT, "TOPLEFT", 1, 2 } },
        assert_eq, "the hook does nothing without a park")
    -- Parked, and Blizzard re-places the frame with fresh points: the
    -- fresh points replace the saved ones.
    mine.BlizzardBags.Park("merchant")
    local fresh = { { "CENTER", UIPARENT, "CENTER", 0, 0 } }
    frame.points = fresh
    postHook()
    samePoints(frame.points, { PARKED }, assert_eq, "the hook parks again")
    mine.BlizzardBags.Unpark("merchant")
    samePoints(frame.points, fresh, assert_eq, "the fresh points are restored")
    mine.restore()
end

function tests.ASecondParkDoesNotLoseTheRealPoints(ns, assert_eq)
    local real = { { "TOPLEFT", UIPARENT, "TOPLEFT", 3, 4 } }
    local frame = makeFakeFrame(true, real)
    local mine = loadBags({ ContainerFrame4 = frame })
    mine.BlizzardBags.Park("bank")
    mine.BlizzardBags.Park("bank")
    samePoints(frame.points, { PARKED }, assert_eq, "still parked")
    mine.BlizzardBags.Unpark("bank")
    samePoints(frame.points, real, assert_eq, "the real points survive")
    mine.restore()
end

function tests.UnparkRestoresOnlyTheMatchingReasonAndShownFrames(ns, assert_eq)
    local realShown = { { "TOPLEFT", UIPARENT, "TOPLEFT", 6, 7 } }
    local shownFrame = makeFakeFrame(true, realShown)
    local realHidden = { { "TOPLEFT", UIPARENT, "TOPLEFT", 8, 9 } }
    local hiddenFrame = makeFakeFrame(true, realHidden)
    local mine = loadBags({ ContainerFrame5 = shownFrame, ContainerFrame6 = hiddenFrame })
    mine.BlizzardBags.Park("bank")
    -- Blizzard closed the second bag itself.
    hiddenFrame.shown = false
    -- A wrong reason unparks nothing.
    mine.BlizzardBags.Unpark("mail")
    assert_eq(mine.BlizzardBags.ParkedFor(), "bank", "a wrong reason keeps the park")
    samePoints(shownFrame.points, { PARKED }, assert_eq, "a wrong reason keeps the frame parked")
    mine.BlizzardBags.Unpark("bank")
    samePoints(shownFrame.points, realShown, assert_eq, "the shown frame is restored")
    samePoints(hiddenFrame.points, { PARKED }, assert_eq,
        "a closed frame stays put until Blizzard places it again")
    assert_eq(mine.BlizzardBags.ParkedFor(), nil, "the park is cleared")
    mine.restore()
end

function tests.CoverWantedTruthTable(ns, assert_eq)
    local mine = loadBags()
    local wanted = mine.BlizzardBags.CoverWanted
    assert_eq(wanted({ replace = true, available = true }), true,
        "the setting and the secure layer show the covers")
    for _, replace in ipairs({ false, nil, "yes" }) do
        assert_eq(wanted({ replace = replace, available = true }), false,
            "replace " .. tostring(replace) .. " must not cover")
    end
    assert_eq(wanted({ replace = true, available = false }), false,
        "no secure layer must not cover")
    assert_eq(wanted({ replace = true, available = true, cursorBusy = true }), false,
        "a busy cursor must not cover")
    assert_eq(wanted({ replace = true, available = true, shift = true }), false,
        "held Shift must not cover")
    assert_eq(wanted({ replace = true, available = true, cursorBusy = nil, shift = nil }), true,
        "unset flags must still cover")
    assert_eq(wanted(nil), false, "nil ctx must not cover")
    assert_eq(wanted("open"), false, "non-table ctx must not cover")
    mine.restore()
end

-- Fake buttons for the backpack and the first bag slot; the other bar
-- button names stay missing, so the covers count only the present ones.
local function fakeBarButtons()
    return {
        MainMenuBarBackpackButton = makeFakeBagButton(),
        CharacterBag0Slot = makeFakeBagButton(),
    }
end

function tests.RefreshBarBuildsOneCoverPerPresentButtonOnce(ns, assert_eq)
    local mine = loadBags(nil, fakeBarButtons())
    _G.InCombatLockdown = function() return false end
    mine.BlizzardBags.RefreshBar()
    assert_eq(#mine.createCalls(), 2, "one cover per present button")
    assert_eq(#mine.covers, 2, "two covers built")
    local first = mine.covers[1]
    assert_eq(first.allPointsOn, _G.MainMenuBarBackpackButton, "cover covers its button")
    assert_eq(first.frameLevel, 20, "cover sits above the button")
    assert_eq(first.clicks[1], "LeftButtonUp", "cover takes left clicks")
    assert_eq(first.mouseMotion, false, "cover takes no mouse motion")
    assert_eq(first.shown, true, "the covers show with the setting on")
    mine.BlizzardBags.RefreshBar()
    assert_eq(#mine.createCalls(), 2, "a second refresh builds nothing")
    mine.restore()
end

function tests.RefreshBarDoesNotBuildInCombat(ns, assert_eq)
    local mine = loadBags(nil, fakeBarButtons())
    _G.InCombatLockdown = function() return true end
    mine.BlizzardBags.RefreshBar()
    assert_eq(#mine.createCalls(), 0, "combat builds no covers")
    mine.restore()
end

function tests.CoverClickTogglesTheUI(ns, assert_eq)
    local mine = loadBags(nil, fakeBarButtons())
    _G.InCombatLockdown = function() return false end
    mine.BlizzardBags.RefreshBar()
    local cover = mine.covers[1]
    cover.scripts.OnClick()
    assert_eq(mine.toggleCalls(), 1, "a click toggles Mehlo Bags")
    cover.scripts.OnClick()
    assert_eq(mine.toggleCalls(), 2, "another click toggles again")
    mine.restore()
end

-- The event frame built at load registers the four refresh events, and
-- firing its OnEvent handler refreshes the bar.
function tests.TheEventFrameRegistersTheFourEventsAndRefreshes(ns, assert_eq)
    local mine = loadBags(nil, fakeBarButtons())
    local frame = mine.eventFrame
    local expected = { "PLAYER_LOGIN", "PLAYER_REGEN_ENABLED",
                       "CURSOR_CHANGED", "MODIFIER_STATE_CHANGED" }
    assert_eq(#frame.events, #expected, "four events registered")
    for index, event in ipairs(expected) do
        assert_eq(frame.events[index], event, event .. " registered")
    end
    assert_eq(type(frame.scripts.OnEvent), "function", "OnEvent is set")
    _G.InCombatLockdown = function() return false end
    frame.scripts.OnEvent()
    assert_eq(mine.covers[1].shown, true, "firing OnEvent refreshes the bar")
    mine.restore()
end

function tests.CoverHidesWithABusyCursorOrHeldShift(ns, assert_eq)
    local mine = loadBags(nil, fakeBarButtons())
    _G.InCombatLockdown = function() return false end
    mine.BlizzardBags.RefreshBar()
    assert_eq(mine.covers[1].shown, true, "the cover shows by default")
    -- A busy cursor frees the button, so a bag or item can be dropped on it.
    _G.GetCursorInfo = function() return "item", 1234 end
    mine.BlizzardBags.RefreshBar()
    assert_eq(mine.covers[1].shown, false, "a busy cursor hides the cover")
    _G.GetCursorInfo = function() return nil end
    -- Held Shift reaches Blizzard's own button, for the default bags.
    _G.IsShiftKeyDown = function() return true end
    mine.BlizzardBags.RefreshBar()
    assert_eq(mine.covers[1].shown, false, "held Shift hides the cover")
    _G.IsShiftKeyDown = function() return false end
    mine.BlizzardBags.RefreshBar()
    assert_eq(mine.covers[1].shown, true, "the cover shows again")
    mine.restore()
end

return tests
