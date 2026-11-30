-- Tests for the pure window size helpers in MehloBags/UI.lua.
local ns = ...
local tests = {}
local UI = ns.UI
assert(UI, "MehloBags/UI.lua must be loaded by an earlier test file first")

-- Test 1: the column inverse of WindowWidth.
function tests.ColumnsForWidthInvertsWindowWidth(ns, assert_eq)
    for n = 10, 16 do
        assert_eq(UI.ColumnsForWidth(UI.WindowWidth(n)), n,
            "exact window width " .. n .. " maps back to " .. n .. " columns")
    end
    for n = 11, 16 do
        assert_eq(UI.ColumnsForWidth(UI.WindowWidth(n) - 1), n - 1,
            "one pixel under " .. n .. " columns gives " .. (n - 1))
    end
    assert_eq(UI.ColumnsForWidth(300), UI.MinColumns(),
        "a width below the minimum window gives the minimum columns")
    assert_eq(UI.ColumnsForWidth(2000), UI.MaxWindowColumns(),
        "a huge width gives the maximum window columns")
    assert_eq(UI.ColumnsForWidth(nil), UI.MaxColumns(),
        "nil width gives the default columns")
    assert_eq(UI.ColumnsForWidth("wide"), UI.MaxColumns(),
        "a string width gives the default columns")
    assert_eq(UI.ColumnsForWidth(0 / 0), UI.MaxColumns(),
        "NaN width gives the default columns")
end

-- Test 2: the column result is always inside the allowed range.
function tests.ColumnsAreBoundedToTheAllowedRange(ns, assert_eq)
    assert_eq(UI.ColumnsForWidth(-50), UI.MinColumns(),
        "a negative width clamps up to the minimum")
    assert_eq(UI.ColumnsForWidth(math.huge), UI.MaxWindowColumns(),
        "infinite width clamps down to the maximum")
end

-- Test 3: without enough content the window keeps its minimum height.
function tests.AutoHeightSmallViewGivesTheMinimum(ns, assert_eq)
    assert_eq(UI.AutoHeight(300, 1080), UI.MinHeight(),
        "small content gives the minimum height")
    assert_eq(UI.AutoHeight(nil, 1080), UI.MinHeight(),
        "no content measurement gives the minimum height")
end

-- Test 4: a full bag view gives the content height, rounded up.
function tests.AutoHeightFullBagsGiveTheContentHeight(ns, assert_eq)
    assert_eq(UI.AutoHeight(700, 1080), 700,
        "content within the cap is used as is")
    assert_eq(UI.AutoHeight(700.2, 1080), 701,
        "fractional content rounds up")
end

-- Test 5: a huge bank view is capped at 85 percent of the screen.
function tests.AutoHeightHugeBankGivesTheCap(ns, assert_eq)
    assert_eq(UI.AutoHeight(3000, 1080), 918,
        "capped at 85 percent of 1080, floored")
    assert_eq(UI.AutoHeight(3000, 1000), 850,
        "capped at 85 percent of 1000, floored")
end

-- Test 6: on a tiny screen the minimum height wins over the cap.
function tests.AutoHeightMinimumWinsOnATinyScreen(ns, assert_eq)
    assert_eq(UI.AutoHeight(800, 500), UI.MinHeight(),
        "the minimum wins when the cap is below it")
end

-- Test 7: no usable screen measurement means no cap, so the minimum.
function tests.AutoHeightWithoutAScreenMeasurementIsTheMinimum(ns, assert_eq)
    assert_eq(UI.AutoHeight(700, nil), UI.MinHeight(),
        "nil screen gives the minimum height")
    assert_eq(UI.AutoHeight(700, 0), UI.MinHeight(),
        "zero screen gives the minimum height")
    assert_eq(UI.AutoHeight(700, -10), UI.MinHeight(),
        "negative screen gives the minimum height")
    assert_eq(UI.AutoHeight(700, 0 / 0), UI.MinHeight(),
        "NaN screen gives the minimum height")
    assert_eq(UI.AutoHeight(700, "big"), UI.MinHeight(),
        "string screen gives the minimum height")
end

-- Test 8: the chrome is the fixed part above the grid.
function tests.WindowChromeHeightIsTheNonGridPart(ns, assert_eq)
    assert_eq(UI.WindowChromeHeight(), 258,
        "chrome is the inset and scroll offsets")
    assert_eq(UI.MinHeight() - UI.WindowChromeHeight(), 282,
        "the visible grid at the minimum is 282")
end

-- Test 9: default size is twelve columns wide and auto-height tall.
local function checkDefaultSize(UI, settings, screenW, screenH, content, assert_eq)
    local width, height = UI.WindowSize(settings, screenW, screenH, content)
    assert_eq(width, UI.WindowWidth(UI.MaxColumns()),
        "default width is twelve columns")
    assert_eq(height, 700, "auto height follows the content")
end

function tests.WindowSizeDefaultsToTwelveColumnsAndAutoHeight(ns, assert_eq)
    local UI = ns.UI
    checkDefaultSize(UI, {}, 1920, 1080, 700, assert_eq)
    checkDefaultSize(UI, nil, 1920, 1080, 700, assert_eq)
    checkDefaultSize(UI, "big", 1920, 1080, 700, assert_eq)
    checkDefaultSize(UI, 5, 1920, 1080, 700, assert_eq)
end

-- Test 10: a saved size always wins over auto-height.
function tests.SavedSizeWinsOverAutoHeight(ns, assert_eq)
    local width, height = UI.WindowSize(
        { windowWidth = 800, windowHeight = 600 }, 1920, 1080, 900)
    assert_eq(width, 800, "the saved width is used")
    assert_eq(height, 600, "the saved height is used")
end

-- Test 11: a saved size is clamped to the column and screen limits.
function tests.SavedSizeIsClampedToTheLimits(ns, assert_eq)
    local width, height = UI.WindowSize(
        { windowWidth = 100, windowHeight = 100 }, 1920, 1080, 700)
    assert_eq(width, UI.WindowWidth(UI.MinColumns()),
        "a tiny width clamps up to the minimum window width")
    assert_eq(height, UI.MinHeight(),
        "a tiny height clamps up to the minimum height")
    width = UI.WindowSize({ windowWidth = 5000 }, 1920, 1080, 700)
    assert_eq(width, UI.WindowWidth(UI.MaxWindowColumns()),
        "a huge width clamps down to the maximum window width")
    width = UI.WindowSize({ windowWidth = 800 }, 700, 1080, 700)
    assert_eq(width, 700,
        "the screen width caps a saved width that would not fit")
    local _, cappedHeight = UI.WindowSize({ windowHeight = 5000 }, 1920, 1080, 700)
    assert_eq(cappedHeight, 1080, "the screen height caps a saved height")
    local _, minHeight = UI.WindowSize({ windowHeight = 600 }, 1920, 500, 700)
    assert_eq(minHeight, UI.MinHeight(),
        "the minimum wins when the screen is shorter than the minimum")
end

-- Test 12: corrupted saved sizes fall back to the defaults.
function tests.CorruptedSavedSizeFallsBackToTheDefaults(ns, assert_eq)
    local UI = ns.UI
    local bad = { "big", true, 0, -3, 0 / 0, math.huge }
    for i = 1, #bad do
        local width, height = UI.WindowSize(
            { windowWidth = bad[i], windowHeight = bad[i] }, 1920, 1080, 700)
        assert_eq(width, UI.WindowWidth(UI.MaxColumns()),
            "bad width " .. tostring(bad[i]) .. " gives the default width")
        assert_eq(height, 700,
            "bad height " .. tostring(bad[i]) .. " gives the auto height")
    end
end

-- Test 13: a placement record validates points and offsets.
function tests.PlacementRecordValidatesPointsAndOffsets(ns, assert_eq)
    local record = UI.PlacementRecord("TOPLEFT", "BOTTOMRIGHT", 5, -6)
    assert_eq(type(record), "table", "a valid placement gives a record")
    assert_eq(record.point, "TOPLEFT", "the point is kept")
    assert_eq(record.relPoint, "BOTTOMRIGHT", "the relative point is kept")
    assert_eq(record.x, 5, "the x offset is kept")
    assert_eq(record.y, -6, "the y offset is kept")
    assert_eq(UI.PlacementRecord("NOT_A_POINT", "BOTTOMRIGHT", 5, -6), nil,
        "a bad point name gives nil")
    assert_eq(UI.PlacementRecord("TOPLEFT", nil, 5, -6), nil,
        "a nil relative point gives nil")
    assert_eq(UI.PlacementRecord("TOPLEFT", "BOTTOMRIGHT", "5", -6), nil,
        "a string x offset gives nil")
    assert_eq(UI.PlacementRecord("TOPLEFT", "BOTTOMRIGHT", 5, 0 / 0), nil,
        "a NaN y offset gives nil")
    assert_eq(UI.PlacementRecord("TOPLEFT", "BOTTOMRIGHT", math.huge, -6), nil,
        "an infinite x offset gives nil")
end

-- Test 14: a valid saved point is used as the placement.
function tests.WindowPlacementUsesTheSavedPoint(ns, assert_eq)
    local anchor = UI.WindowPlacement(
        { windowPoint = { point = "TOPLEFT", relPoint = "TOPLEFT",
            x = 100, y = -200 } }, 1920, 1080)
    assert_eq(anchor.point, "TOPLEFT", "the saved point is used")
    assert_eq(anchor.relPoint, "TOPLEFT", "the saved relative point is used")
    assert_eq(anchor.x, 100, "the saved x is used")
    assert_eq(anchor.y, -200, "the saved y is used")
end

-- Test 15: off-screen or corrupted points fall back to the default anchor.
function tests.WindowPlacementFallsBackWhenOffScreenOrCorrupted(ns, assert_eq)
    local UI = ns.UI
    local default = UI.WindowAnchor()
    local function checkDefault(anchor, message)
        assert_eq(anchor.point, default.point, message)
        assert_eq(anchor.relPoint, default.relPoint, message)
        assert_eq(anchor.x, default.x, message)
        assert_eq(anchor.y, default.y, message)
    end
    local offX = { windowPoint = { point = "TOPLEFT", relPoint = "TOPLEFT",
        x = 5000, y = -200 } }
    checkDefault(UI.WindowPlacement(offX, 1920, 1080),
        "an x past the screen width gives the default anchor")
    local offY = { windowPoint = { point = "TOPLEFT", relPoint = "TOPLEFT",
        x = 100, y = -9000 } }
    checkDefault(UI.WindowPlacement(offY, 1920, 1080),
        "a y past the screen height gives the default anchor")
    checkDefault(UI.WindowPlacement({ windowPoint = "corrupted" }, 1920, 1080),
        "a windowPoint that is a string gives the default anchor")
    checkDefault(UI.WindowPlacement("corrupted", 1920, 1080),
        "string settings give the default anchor")
    checkDefault(UI.WindowPlacement(
        { windowPoint = { point = "NOT_A_POINT", relPoint = "TOPLEFT",
            x = 100, y = -200 } }, 1920, 1080),
        "a bad point name gives the default anchor")
    checkDefault(UI.WindowPlacement(nil, 1920, 1080),
        "nil settings give the default anchor")
    local saved = { windowPoint = { point = "TOPLEFT", relPoint = "TOPLEFT",
        x = 100, y = -200 } }
    local anchor = UI.WindowPlacement(saved, nil, nil)
    assert_eq(anchor.point, "TOPLEFT",
        "a valid saved point is still used with no screen measurement")
end

-- Test 16: the resize grip tip mentions both actions.
function tests.GripTipSaysBothActions(ns, assert_eq)
    assert_eq(UI.GRIP_TIP,
        "Drag to resize. Right-click to fit to contents.",
        "the grip tip explains dragging and right-clicking")
end

-- Test 17: the search box keeps its full width when there is room.
function tests.SearchBoxKeepsFullWidthWhenThereIsRoom(ns, assert_eq)
    assert_eq(UI.SearchBoxWidth(600, 300), UI.SEARCH_MAX_WIDTH,
        "a wide inset leaves the maximum search box width")
end

-- Test 18: the search box shrinks to clear the last view tab.
function tests.SearchBoxShrinksToClearTheLastTab(ns, assert_eq)
    local width = UI.SearchBoxWidth(600, 460)
    assert_eq(width, 120, "the box gives up width before covering the tab")
    assert_eq(460 + 12 + width + 8 <= 600, true,
        "the box plus its gaps never passes the tab")
end

-- Test 19: the search box has a floor.
function tests.SearchBoxHasAFloor(ns, assert_eq)
    assert_eq(UI.SearchBoxWidth(600, 580), UI.SEARCH_MIN_WIDTH,
        "a tiny inset still leaves the minimum search box width")
end

-- Test 20: missing or NaN geometry gives the full width.
function tests.SearchBoxWithoutGeometryUsesFullWidth(ns, assert_eq)
    assert_eq(UI.SearchBoxWidth(nil, 300), UI.SEARCH_MAX_WIDTH,
        "a missing inset edge gives the maximum width")
    assert_eq(UI.SearchBoxWidth(0 / 0, 300), UI.SEARCH_MAX_WIDTH,
        "a NaN inset edge gives the maximum width")
end

return tests
