local ns = ...

-- Window.lua tests run against the fake client world: every test installs
-- the fakes, loads the MehloMarket namespace fresh, and reads only what the
-- fakes recorded.
local H = assert(loadfile("tests/mehlomarket_window_fakes.lua"))()

local tests = {}

-- Pure: Window.AgeText(now, seen)
function tests.AgeTextBoundaries(ns, assert_eq)
    H.withWorld(function(world)
        local mns = world.load()
        local W = mns.Window
        local cases = {
            { 0, "just now" },
            { 59, "just now" },
            { 60, "1 minute old" },
            { 120, "2 minutes old" },
            { 3600, "1 hour old" },
            { 10800, "3 hours old" },
            { 86400, "1 day old" },
            { 172800, "2 days old" },
        }
        for _, case in ipairs(cases) do
            local age, want = case[1], case[2]
            assert_eq(W.AgeText(1000 + age, 1000), want,
                "AgeText age " .. age)
        end
        -- A negative age (seen in the future) counts as 0.
        assert_eq(W.AgeText(95, 100), "just now", "negative age is just now")
    end)
end

function tests.AgeTextNilInputs(ns, assert_eq)
    H.withWorld(function(world)
        local mns = world.load()
        local W = mns.Window
        assert_eq(W.AgeText(nil, 1), nil, "nil now gives nil")
        assert_eq(W.AgeText(1, nil), nil, "nil seen gives nil")
        assert_eq(W.AgeText("1", 1), nil, "string now gives nil")
        assert_eq(W.AgeText(1, "1"), nil, "string seen gives nil")
    end)
end

-- Pure: Window.PriceAge(db, now, newestSeen)
function tests.PriceAgeCases(ns, assert_eq)
    H.withWorld(function(world)
        local mns = world.load()
        local W = mns.Window
        local now = world.now

        -- A requested snapshot that has not arrived reads as loading.
        local db = { replicateRequested = now - 10 }
        local text, missing = W.PriceAge(db, now, now - 60)
        assert_eq(text, "loading", "loading text while snapshot pending")
        assert_eq(missing, false, "loading is not missing")

        -- A delivered snapshot wins over the newest price's seen time.
        db = { replicateRequested = now - 5000, replicateDelivered = now - 120 }
        text, missing = W.PriceAge(db, now, now - 7200)
        assert_eq(text, "2 minutes old", "delivered snapshot age")
        assert_eq(missing, false, "delivered snapshot is not missing")

        -- Without a delivery, the newest price seen time is used.
        db = {}
        text, missing = W.PriceAge(db, now, now - 7200)
        assert_eq(text, "2 hours old", "newest seen fallback age")
        assert_eq(missing, false, "newest seen fallback is not missing")

        -- Nothing at all: none yet, and the price is missing.
        text, missing = W.PriceAge({}, now, nil)
        assert_eq(text, "none yet", "no prices gives none yet")
        assert_eq(missing, true, "no prices is missing")
    end)
end

-- Pure: Window.CountPrices(db)
function tests.CountPricesCountsOnlyUnitEntries(ns, assert_eq)
    H.withWorld(function(world)
        local mns = world.load()
        local W = mns.Window
        local db = { prices = {
            [1] = { unit = 5, seen = 100, history = { { day = 1, unit = 5 } } },
            -- History only, no listing: not counted.
            [2] = { seen = 300, history = { { day = 1, unit = 2 } } },
            [3] = { unit = 7, seen = 200 },
        } }
        local count, newestSeen = W.CountPrices(db)
        assert_eq(count, 2, "only entries with unit are counted")
        assert_eq(newestSeen, 200, "newest seen is the newest counted entry")

        count, newestSeen = W.CountPrices({})
        assert_eq(count, 0, "no prices counts zero")
        assert_eq(newestSeen, nil, "no prices gives nil newest seen")
    end)
end

-- Pure: Window.ValidPlace(place, screenW, screenH, width, height)
function tests.ValidPlaceAcceptsAndRejects(ns, assert_eq)
    H.withWorld(function(world)
        local mns = world.load()
        local V = mns.Window.ValidPlace
        assert_eq(V({ point = "CENTER", relPoint = "CENTER", x = 0, y = 0 },
            1000, 800, 340, 300), true, "centered place is valid")
        assert_eq(V({ point = "CENTER", relPoint = "CENTER", x = 5000, y = 0 },
            1000, 800, 340, 300), false, "far off screen right is invalid")
        assert_eq(V({ point = "CENTER", relPoint = "CENTER", x = -800, y = 0 },
            1000, 800, 340, 300), false, "far off screen left is invalid")
        assert_eq(V({ point = "CENTER", relPoint = "CENTER", x = 0, y = -600 },
            1000, 800, 340, 300), false, "far off screen bottom is invalid")
        assert_eq(V({ point = "TOPLEFT", relPoint = "TOPLEFT", x = 10, y = -10 },
            1000, 800, 340, 300), true, "slightly inset topleft is valid")
    end)
end

-- Saved place: OnDragStop stores the point, a reload restores it.
function tests.DragStopSavesPointAndReloadRestores(ns, assert_eq)
    H.withWorld(function(world)
        local mns = world.load()
        mns.Window.Toggle()
        local win = _G.MehloMarketWindow
        assert_eq(type(win), "table", "toggle created the window frame")

        win.dropPoint = { "TOPLEFT", _G.UIParent, "TOPLEFT", 10, -20 }
        win.scripts.OnDragStop(win)
        local place = mns.db.windowPoint
        assert_eq(type(place), "table", "OnDragStop saved a windowPoint")
        assert_eq(place.point, "TOPLEFT", "saved point")
        assert_eq(place.relPoint, "TOPLEFT", "saved relPoint")
        assert_eq(place.x, 10, "saved x")
        assert_eq(place.y, -20, "saved y")

        -- Simulate a relog: fresh namespace, same saved db.
        local savedDb = mns.db
        _G.UISpecialFrames = {}
        _G.MehloMarketWindow = nil
        local mns2 = world.load()
        mns2.db = mns2.Market.EnsureDB(savedDb)
        _G.MehloMarketDB = mns2.db
        mns2.Window.Toggle()
        local win2 = _G.MehloMarketWindow
        assert_eq(type(win2), "table", "reload created a window frame")
        local last = win2.points[#win2.points]
        assert_eq(last[1], "TOPLEFT", "restored point anchor")
        assert_eq(last[2], _G.UIParent, "restored relative frame")
        assert_eq(last[3], "TOPLEFT", "restored relative point")
        assert_eq(last[4], 10, "restored x")
        assert_eq(last[5], -20, "restored y")
    end)
end

-- Market.EnsureDB repairs an unusable saved windowPoint to nil.
function tests.EnsureDBDropsBadWindowPoints(ns, assert_eq)
    H.withWorld(function(world)
        local mns = world.load()
        local bad = {
            "junk",
            { point = "NOWHERE", relPoint = "TOPLEFT", x = 0, y = 0 },
            { point = "TOPLEFT", relPoint = "TOPLEFT", x = "1", y = 0 },
            { point = "TOPLEFT", relPoint = "TOPLEFT", x = 0 / 0, y = 0 },
            { point = "TOPLEFT", relPoint = "TOPLEFT", x = math.huge, y = 0 },
        }
        for index = 1, #bad do
            local db = { windowPoint = bad[index] }
            mns.Market.EnsureDB(db)
            assert_eq(db.windowPoint, nil,
                "bad windowPoint " .. index .. " repaired to nil")
        end
        -- A sound place survives the repair.
        local good = { point = "TOPLEFT", relPoint = "TOPLEFT", x = 10, y = -20 }
        local db = { windowPoint = good }
        mns.Market.EnsureDB(db)
        assert_eq(db.windowPoint, good, "valid windowPoint is kept")
    end)
end

-- An off-screen saved place falls back to the centered default.
function tests.OffScreenSavedPointOpensCentered(ns, assert_eq)
    H.withWorld(function(world)
        local mns = world.load()
        mns.db.windowPoint = { point = "CENTER", relPoint = "CENTER", x = 5000, y = 0 }
        mns.Market.EnsureDB(mns.db)
        mns.Window.Toggle()
        local win = _G.MehloMarketWindow
        local last = win.points[#win.points]
        assert_eq(last[1], "CENTER", "fallback point anchor")
        assert_eq(last[2], _G.UIParent, "fallback relative frame")
        assert_eq(last[3], "CENTER", "fallback relative point")
        assert_eq(last[4], 0, "fallback x")
        assert_eq(last[5], 0, "fallback y")
    end)
end

-- The addon compartment click toggles the window, combat or not, and never
-- opens the settings panel.
function tests.CompartmentClickTogglesWindow(ns, assert_eq)
    H.withWorld(function(world)
        local mns = world.load()
        local opened = 0
        _G.Settings = {
            OpenToCategory = function() opened = opened + 1 end,
        }
        mns.Settings.category = { GetID = function() return 42 end }

        _G.MehloMarket_OnCompartmentClick()
        local win = _G.MehloMarketWindow
        assert_eq(type(win), "table", "click created the window frame")
        assert_eq(win:IsShown(), true, "first click shows the window")

        _G.MehloMarket_OnCompartmentClick()
        assert_eq(win:IsShown(), false, "second click hides the window")

        -- Even in combat lockdown the window toggles.
        world.combat = true
        _G.MehloMarket_OnCompartmentClick()
        assert_eq(win:IsShown(), true, "click in combat shows the window")
        assert_eq(opened, 0, "settings panel was never opened")
    end)
end

-- /mehlomarket toggles the window; "paths" keeps auditing and does not
-- toggle.
function tests.SlashCommandTogglesWindow(ns, assert_eq)
    H.withWorld(function(world)
        local mns = world.load()
        local win = _G.MehloMarketWindow
        mns.Window.Toggle()
        win = _G.MehloMarketWindow
        assert_eq(win:IsShown(), true, "window shown before slash tests")

        local slash = _G.SlashCmdList["MEHLOMARKET"]
        assert_eq(type(slash), "function", "slash command registered")

        slash("")
        assert_eq(win:IsShown(), false, "empty arg toggles (hides)")
        slash("")
        assert_eq(win:IsShown(), true, "empty arg toggles again (shows)")
        slash("   ")
        assert_eq(win:IsShown(), false, "whitespace arg toggles too")

        -- "paths" only audits: stub the audit, collect the prints, and the
        -- window must stay where it was.
        mns.Keep.Audit = function() return {} end
        local printed = {}
        local realPrint = _G.print
        _G.print = function(text) printed[#printed + 1] = text end
        slash("paths")
        _G.print = realPrint
        assert_eq(win:IsShown(), false, "paths does not toggle the window")
        assert_eq(#printed > 0, true, "paths still printed its report")
    end)
end

return tests
