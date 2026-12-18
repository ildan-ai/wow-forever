-- Tests for the pure MehloGear window helpers: the sidebar row and name
-- width helpers, the sheet height, the window size and placement clamps,
-- and the settings sanitizer's saved window fields. No frame is needed.
local _ = ...
local ns = {}
_G.UISpecialFrames = {}
_G.SlashCmdList = {}
for _, name in ipairs({ "Data.lua", "Weights.lua", "Judge.lua", "Sheet.lua", "UI.lua" }) do
    local chunk = loadfile("MehloGear/" .. name)
    assert(chunk, "cannot load MehloGear/" .. name)
    chunk("MehloGear", ns)
end
local UI, Gear = ns.UI, ns.Gear
local tests = {}

local function wrapClass(t) return "<c>" .. t .. "</c>" end
local function wrapGray(t) return "<g>" .. t .. "</g>" end

-- 1. The sidebar row: name in class or gray wrap, level and you suffixes.
function tests.SidebarRowLineSplitsNameAndSuffix(_, assert_eq)
    local nameText, suffixText = UI.SidebarRowLine(
        { name = "Sila", surname = "Dawnvale", level = 40 }, true, false,
        wrapClass, wrapGray)
    assert_eq(nameText, "<c>Sila Dawnvale</c>", "name plus surname wrapped")
    assert_eq(suffixText, "<g> (40)</g><g> (you)</g>", "level then you suffix")
    nameText, suffixText = UI.SidebarRowLine({ name = "Sila", level = 60 },
        false, false, wrapClass, wrapGray)
    assert_eq(nameText, "<c>Sila</c>", "name alone wrapped")
    assert_eq(suffixText, "<g> (60)</g>", "level suffix without you")
    _, suffixText = UI.SidebarRowLine({ name = "Sila" }, true, false,
        wrapClass, wrapGray)
    assert_eq(suffixText, "<g> (you)</g>", "current without a level")
    _, suffixText = UI.SidebarRowLine({ name = "Sila", level = 60 }, true,
        false, wrapClass, wrapGray)
    assert_eq(suffixText, "<g> (60)</g><g> (you)</g>", "current with a level")
    _, suffixText = UI.SidebarRowLine({ name = "Sila", level = "x" }, false,
        false, wrapClass, wrapGray)
    assert_eq(suffixText, "", "a string level gives no level part")
    nameText = select(1, UI.SidebarRowLine({ name = "Zed" }, false, true,
        wrapClass, wrapGray))
    assert_eq(nameText, "<g>Zed</g>", "unrecorded name is gray")
    nameText = select(1, UI.SidebarRowLine({ name = "" }, false, false,
        wrapClass, wrapGray))
    assert_eq(nameText, "<c>Unknown</c>", "an empty name reads Unknown")
end

-- 1b. The row line carries no item level: the level leaves the row and
-- lives in the row's tooltip instead.

function tests.SidebarRowLineCarriesNoItemLevel(_, assert_eq)
    local nameText, suffixText = UI.SidebarRowLine(
        { name = "Sila", level = 60, slots = { [1] = { itemID = 1, itemLevel = 15 } } },
        true, false, wrapClass, wrapGray)
    assert_eq(nameText, "<c>Sila</c>", "the name alone is wrapped")
    assert_eq(suffixText, "<g> (60)</g><g> (you)</g>", "level and you, no item level")
end

-- 2. The name width: the name clips, never the suffix.
function tests.SidebarNameWidthClipsTheNameNeverTheSuffix(_, assert_eq)
    assert_eq(UI.SidebarNameWidth(50, 30, 140), 50, "room enough keeps the name")
    assert_eq(UI.SidebarNameWidth(200, 30, 140), 110, "the name gives up width")
    assert_eq(UI.SidebarNameWidth(200, 500, 140), 0, "a huge suffix leaves nothing")
    assert_eq(UI.SidebarNameWidth(nil, 30, 140), 110,
        "an unmeasured name is unbounded")
    assert_eq(UI.SidebarNameWidth(50, nil, 140), 50,
        "an unmeasured suffix takes no room")
end

-- 3. The window's current size.
function tests.MinSizeIsTheWindowSize(_, assert_eq)
    assert_eq(UI.MinWidth(), 644, "the minimum width")
    assert_eq(UI.MinHeight(), 590, "the minimum height")
end

function tests.MinSizeIsMeasuredFromTheContent(_, assert_eq)
    assert_eq(UI.SheetMinWidth(), 218, "the sheet's own minimum width")
    local rect = UI.StatsRect()
    assert_eq(UI.MinWidth(),
        200 + UI.SheetMinWidth() + rect.gap + rect.width + rect.edge,
        "the minimum width adds the sidebar, sheet and stats columns")
    assert_eq(UI.MinWidth() < 696, true, "the minimum shrank below 696")
    assert_eq(UI.MinHeight(), UI.SheetHeight() + 115,
        "the minimum height adds the chrome to the sheet")
    local width, height = UI.DefaultSize()
    assert_eq(width, 716, "the default width")
    assert_eq(height, 590, "the default height")
end

-- 4. The sheet height is the content from the header line top to the
-- bottom weapon row tail plus an 8 px bottom margin. With the current
-- constants: SLOTS_TOP = -40, #LEFT_SLOTS = 8, SLOT_SIZE = 37,
-- SLOT_GAP = 4, so:
--   -SLOTS_TOP = 40, plus the 8 rows below it: 8 * 41 + 4 = 332
--   the sheet's own top edge is y = 0 (the header sits 8 px inside it)
--   contentHeight = 40 + 332 + 37 = 409
--   plus margin: 409 + 8 = 417
-- plus the two-line priority block adds 30 and the two one-line blocks (pull, sequence) add 28, giving 475.
-- The result must be positive and must fit within the window at minimum
-- height (UI.MinHeight = 590) after accounting for the title area, which
-- keeps the sheet from hitting the frame's bottom edge.
function tests.SheetHeightIsPositiveAndFitsInTheWindow(_, assert_eq)
    local h = UI.SheetHeight()
    assert_eq(h > 0, true, "SheetHeight is positive")
    assert_eq(h, 475, "SheetHeight from current constants")
    assert_eq(h <= UI.MinHeight(), true, "SheetHeight fits inside the minimum window height")
end

-- 5. A placement record validates points and offsets.
function tests.PlacementRecordValidatesPointsAndOffsets(_, assert_eq)
    local record = UI.PlacementRecord("TOPLEFT", "TOPLEFT", 12, -30)
    assert_eq(record ~= nil, true, "a valid placement gives a record")
    assert_eq(record.point, "TOPLEFT", "the point is kept")
    assert_eq(record.relPoint, "TOPLEFT", "the relative point is kept")
    assert_eq(record.x, 12, "the x offset is kept")
    assert_eq(record.y, -30, "the y offset is kept")
    assert_eq(UI.PlacementRecord("NOT_A_POINT", "TOPLEFT", 12, -30), nil,
        "a bad point name gives nil")
    assert_eq(UI.PlacementRecord("TOPLEFT", "TOPLEFT", 0 / 0, -30), nil,
        "a NaN x gives nil")
    assert_eq(UI.PlacementRecord("TOPLEFT", "TOPLEFT", 12, math.huge), nil,
        "an infinite y gives nil")
    assert_eq(UI.PlacementRecord(nil, nil, nil, nil), nil, "nil gives nil")
end

-- 5. Only the nine anchor names count.
function tests.IsAnchorPointAcceptsOnlyTheNineNames(_, assert_eq)
    local valid = { "TOPLEFT", "TOP", "TOPRIGHT", "LEFT", "CENTER", "RIGHT",
        "BOTTOMLEFT", "BOTTOM", "BOTTOMRIGHT" }
    for _, name in ipairs(valid) do
        assert_eq(Gear.IsAnchorPoint(name), true, name .. " is an anchor point")
    end
    assert_eq(Gear.IsAnchorPoint("MIDDLE"), false, "MIDDLE is not one")
    assert_eq(Gear.IsAnchorPoint(nil), false, "nil is not one")
    assert_eq(Gear.IsAnchorPoint(5), false, "a number is not one")
end

-- 6. The window size: default, kept, raised, capped.
function tests.WindowSizeDefaultsClampsAndCaps(_, assert_eq)
    local width, height = UI.WindowSize(nil, 1920, 1080)
    assert_eq(width, 716, "no settings gives the default width")
    assert_eq(height, 590, "no settings gives the default height")
    width, height = UI.WindowSize("junk", 1920, 1080)
    assert_eq(width, 716, "non-table settings give the default width")
    width, height = UI.WindowSize({}, 1920, 1080)
    assert_eq(height, 590, "empty settings give the default height")
    width, height = UI.WindowSize({ windowWidth = 700, windowHeight = 800 },
        1920, 1080)
    assert_eq(width, 700, "a kept width")
    assert_eq(height, 800, "a kept height")
    width, height = UI.WindowSize({ windowWidth = 100, windowHeight = 100 },
        1920, 1080)
    assert_eq(width, 644, "a tiny width clamps up")
    assert_eq(height, 590, "a tiny height clamps up")
    width, height = UI.WindowSize({ windowWidth = 5000, windowHeight = 5000 },
        1920, 1080)
    assert_eq(width, 1920, "a huge width caps at the screen width")
    assert_eq(height, 1080, "a huge height caps at the screen height")
    width, height = UI.WindowSize({ windowWidth = 5000, windowHeight = 5000 },
        400, 300)
    assert_eq(width, 644, "on a tiny screen the minimum width wins")
    assert_eq(height, 590, "on a tiny screen the minimum height wins")
    width, height = UI.WindowSize({ windowWidth = 5000, windowHeight = 5000 })
    assert_eq(width, 5000, "no screen applies no width cap")
    assert_eq(height, 5000, "no screen applies no height cap")
    local bad = { ["NaN"] = 0 / 0, ["infinite"] = math.huge, ["zero"] = 0,
        ["negative"] = -3, ["string"] = "700" }
    for name, value in pairs(bad) do
        width, height = UI.WindowSize({ windowWidth = value, windowHeight = value },
            1920, 1080)
        assert_eq(width, 716, "a " .. name .. " width is not saved")
        assert_eq(height, 590, "a " .. name .. " height is not saved")
    end
end

-- 6. The default window size is capped at the screen like a saved size.
function tests.WindowSizeDefaultIsCappedAtTheScreen(_, assert_eq)
    local width, height = UI.WindowSize(nil, 700, 600)
    assert_eq(width, 700, "the default width is capped at the screen width")
    assert_eq(height, 590, "the default height fits the screen height")
    width, height = UI.WindowSize({}, 700, 500)
    assert_eq(width, 700, "the default width is capped on a short screen")
    assert_eq(height, 590, "on a short screen the minimum height wins")
    width, height = UI.WindowSize(nil, 600, 600)
    assert_eq(width, 644, "on a narrow screen the minimum width wins")
    width, height = UI.WindowSize(nil, 1920, 1080)
    assert_eq(width, 716, "a big screen gives the default width")
    assert_eq(height, 590, "a big screen gives the default height")
    width, height = UI.WindowSize(nil)
    assert_eq(width, 716, "no screen applies no width cap to the default")
    assert_eq(height, 590, "no screen applies no height cap to the default")
end

-- 7. The window placement: default, kept, clamped to the screen.
function tests.WindowPlacementUsesSavesOrTheDefault(_, assert_eq)
    local function checkDefault(anchor, message)
        assert_eq(anchor.point, "CENTER", message)
        assert_eq(anchor.relPoint, "CENTER", message)
        assert_eq(anchor.x, 0, message)
        assert_eq(anchor.y, 0, message)
    end
    checkDefault(UI.WindowPlacement(nil, 1920, 1080), "nil settings: default")
    checkDefault(UI.WindowPlacement({}, 1920, 1080), "empty settings: default")
    local anchor = UI.WindowPlacement(
        { windowPoint = { point = "TOPLEFT", relPoint = "TOPLEFT",
            x = 12, y = -30 } }, 1920, 1080)
    assert_eq(anchor.point, "TOPLEFT", "the saved point is used")
    assert_eq(anchor.relPoint, "TOPLEFT", "the saved relative point is used")
    assert_eq(anchor.x, 12, "the saved x is used")
    assert_eq(anchor.y, -30, "the saved y is used")
    checkDefault(UI.WindowPlacement(
        { windowPoint = { point = "TOPLEFT", relPoint = "TOPLEFT",
            x = 5000, y = -30 } }, 1920, 1080), "an off-screen x: default")
    checkDefault(UI.WindowPlacement(
        { windowPoint = { point = "TOPLEFT", relPoint = "TOPLEFT",
            x = 12, y = -9000 } }, 1920, 1080), "an off-screen y: default")
    checkDefault(UI.WindowPlacement(
        { windowPoint = { point = "NOT_A_POINT", relPoint = "TOPLEFT",
            x = 12, y = -30 } }, 1920, 1080), "a bad anchor: default")
    anchor = UI.WindowPlacement(
        { windowPoint = { point = "TOPLEFT", relPoint = "TOPLEFT",
            x = 12, y = -30 } })
    assert_eq(anchor.x, 12, "no screen applies no clamp")
end

-- 8. The sanitizer: the window fields survive or reset, and the booleans
-- still repair.
local function validPoint()
    return { point = "TOPLEFT", relPoint = "TOPLEFT", x = 12, y = -30 }
end

function tests.EnsureDBSanitizesTheWindowFields(_, assert_eq)
    local db = Gear.EnsureDB({ settings = {
        windowWidth = 700, windowHeight = 800, windowPoint = validPoint() } })
    assert_eq(db.settings.windowWidth, 700, "a valid width survives")
    assert_eq(db.settings.windowHeight, 800, "a valid height survives")
    local point = db.settings.windowPoint
    assert_eq(point ~= nil, true, "a valid point survives")
    assert_eq(point.point, "TOPLEFT", "point kept")
    assert_eq(point.relPoint, "TOPLEFT", "relPoint kept")
    assert_eq(point.x, 12, "x kept")
    assert_eq(point.y, -30, "y kept")
    local bad = { ["zero"] = 0, ["negative"] = -5, ["NaN"] = 0 / 0,
        ["infinite"] = math.huge, ["string"] = "700", ["boolean"] = true }
    for name, value in pairs(bad) do
        db = Gear.EnsureDB({ settings = { windowWidth = value,
            windowHeight = value } })
        assert_eq(db.settings.windowWidth, nil, "a " .. name .. " width resets")
        assert_eq(db.settings.windowHeight, nil, "a " .. name .. " height resets")
    end
    local extra = validPoint()
    extra.junk = true
    db = Gear.EnsureDB({ settings = { windowPoint = extra } })
    point = db.settings.windowPoint
    assert_eq(point ~= extra, true, "the point is a rebuilt table")
    assert_eq(point.junk, nil, "unknown extra keys are dropped")
    assert_eq(point.x, 12, "the rebuilt point keeps x")
    local badPoints = { ["a string"] = "x", ["a NaN x"] = { point = "TOPLEFT",
        relPoint = "TOPLEFT", x = 0 / 0, y = 1 },
        ["a bad anchor"] = { point = "MIDDLE", relPoint = "TOPLEFT", x = 1, y = 1 } }
    for name, badPoint in pairs(badPoints) do
        db = Gear.EnsureDB({ settings = { windowPoint = badPoint } })
        assert_eq(db.settings.windowPoint, nil,
            "an invalid windowPoint (" .. name .. ") becomes nil")
    end
    db = Gear.EnsureDB(nil)
    assert_eq(db.settings.windowWidth, nil, "a fresh db has no width")
    assert_eq(db.settings.windowHeight, nil, "a fresh db has no height")
    assert_eq(db.settings.windowPoint, nil, "a fresh db has no point")
    assert_eq(db.settings.enchantMark, true, "the mark is on by default")
    assert_eq(db.settings.tooltipLine, true, "the line is on by default")
    db = Gear.EnsureDB({ settings = { enchantMark = "x" } })
    assert_eq(db.settings.enchantMark, true, "a string enchantMark repairs to true")
end

function tests.EnsureDBWindowFieldsRoundTripTwoLoads(_, assert_eq)
    local db = Gear.EnsureDB({ settings = {
        windowWidth = 700, windowHeight = 800,
        windowPoint = validPoint() } })
    local width = db.settings.windowWidth
    local height = db.settings.windowHeight
    local point = db.settings.windowPoint
    local p, rel, x, y = point.point, point.relPoint, point.x, point.y
    db = Gear.EnsureDB(db)
    assert_eq(db.settings.windowWidth, width, "windowWidth survives the second load")
    assert_eq(db.settings.windowWidth, 700, "windowWidth keeps its original value")
    assert_eq(db.settings.windowHeight, height, "windowHeight survives the second load")
    assert_eq(db.settings.windowHeight, 800, "windowHeight keeps its original value")
    local point2 = db.settings.windowPoint
    assert_eq(point2.point, p, "point survives the second load")
    assert_eq(point2.point, "TOPLEFT", "point keeps its original value")
    assert_eq(point2.relPoint, rel, "relPoint survives the second load")
    assert_eq(point2.relPoint, "TOPLEFT", "relPoint keeps its original value")
    assert_eq(point2.x, x, "x survives the second load")
    assert_eq(point2.x, 12, "x keeps its original value")
    assert_eq(point2.y, y, "y survives the second load")
    assert_eq(point2.y, -30, "y keeps its original value")
end

-- Whether the sheet shows the 3D model: only the logged-in character's
-- own save can be dressed, so anything else hides the model.
function tests.ShowsModelOnlyForTheLoggedInCharacter(_, assert_eq)
    assert_eq(UI.ShowsModel("Player-1", "Player-1", false), true,
        "the logged-in character shows the model")
    assert_eq(UI.ShowsModel("Player-1", "Player-1", nil), true,
        "a non unrecorded flag keeps the model")
    assert_eq(UI.ShowsModel("Player-1", "Player-2", false), false,
        "another character hides the model")
    assert_eq(UI.ShowsModel("Player-1", "Player-1", true), false,
        "an unrecorded entry hides the model")
    assert_eq(UI.ShowsModel(nil, "Player-1", false), false,
        "no selection hides the model")
    assert_eq(UI.ShowsModel("Player-1", nil, false), false,
        "not logged in hides the model")
    assert_eq(UI.ShowsModel(nil, nil, false), false,
        "nothing selected and nobody logged in hides the model")
    assert_eq(UI.ShowsModel("", "", false), false,
        "an empty guid hides the model")
end

-- The model's place on the sheet: clear of the left column, wide enough
-- to matter, below the item level line, extending down and ending inside
-- the sheet.
function tests.ModelRectSitsBetweenTheColumnsAndAboveTheBottomRow(_, assert_eq)
    local rect = UI.ModelRect()
    local layout = UI.SheetLayout(true)
    assert_eq(rect.left > layout.leftX + 37, true,
        "the model clears the left column's 37 wide slot")
    assert_eq(layout.width - 2 * rect.left > 100, true,
        "the model is more than 100 wide")
    assert_eq(rect.top <= -58, true,
        "the model starts below the item level text at -36")
    assert_eq(rect.bottom, 107, "the bottom is a positive offset from the sheet's bottom edge")
    assert_eq(rect.bottom, UI.BottomRowOffset() + 37 + 4,
        "the bottom is the weapon row offset plus a slot and a gap")
    assert_eq(UI.SheetHeight() + rect.top - rect.bottom, 298,
        "the model's height at the minimum window")
end

-- The sheet's bottom anchor: the weapon row sits a fixed distance above
-- the sheet's bottom edge, and the priority block ends just below it.
function tests.SheetBottomAnchors(_, assert_eq)
    assert_eq(UI.BottomRowOffset(), 66, "the weapon row's offset up from the bottom")
    local priority = UI.PriorityRect()
    assert_eq(priority.bottom, 32, "the priority block's bottom offset")
    assert_eq(priority.height, 30, "the priority block's height")
    assert_eq(priority.top, nil, "the top field is gone")
    local sequence = UI.SequenceRect()
    assert_eq(sequence.bottom, 4, "the sequence line's bottom offset")
    assert_eq(sequence.height, 14, "the sequence line's height")
    local pull = UI.PullRect()
    assert_eq(pull.bottom, 18, "the pull line's bottom offset")
    assert_eq(pull.height, 14, "the pull line's height")
    assert_eq(pull.bottom, sequence.bottom + sequence.height,
        "the pull line sits right above the sequence line")
    assert_eq(pull.bottom + pull.height, priority.bottom,
        "the pull line sits right under the priority block")
    assert_eq(priority.bottom + priority.height + 4, UI.BottomRowOffset(),
        "the priority block plus the gap reaches the weapon row")
end

-- The header arrow texture follows the collapsed state.
function tests.HeaderArrowTextureFollowsTheState(_, assert_eq)
    assert_eq(UI.HeaderArrowTexture("collapsed"),
        "Interface\\Buttons\\UI-PlusButton-UP", "collapsed shows the plus")
    assert_eq(UI.HeaderArrowTexture("expanded"),
        "Interface\\Buttons\\UI-MinusButton-UP", "expanded shows the minus")
    assert_eq(UI.HeaderArrowTexture(nil),
        "Interface\\Buttons\\UI-MinusButton-UP",
        "anything else shows the minus")
end

-- The stats row width fits inside the stats pane.
function tests.StatsRowWidthFitsThePane(_, assert_eq)
    assert_eq(UI.StatsRowWidth(), 188, "the scroll child's width")
    assert_eq(UI.StatsRowWidth(), UI.StatsRect().width - 22,
        "the width is the pane minus the scrollbar")
end

function tests.RowZoneLineReturnsZoneString(_, assert_eq)
    assert_eq(UI.RowZoneLine({ zone = "Elwynn Forest" }), "Zone: Elwynn Forest",
        "a zone string returns the formatted text")
end

function tests.RowZoneLineReturnsNilForNoZone(_, assert_eq)
    assert_eq(UI.RowZoneLine({ name = "A" }), nil, "no zone returns nil")
end

function tests.RowZoneLineReturnsNilForEmptyZone(_, assert_eq)
    assert_eq(UI.RowZoneLine({ zone = "" }), nil, "empty string zone returns nil")
end

function tests.RowZoneLineReturnsNilForNumberZone(_, assert_eq)
    assert_eq(UI.RowZoneLine({ zone = 5 }), nil, "number zone returns nil")
end

function tests.RowZoneLineReturnsNilForNilRecord(_, assert_eq)
    assert_eq(UI.RowZoneLine(nil), nil, "nil record returns nil")
end

return tests
