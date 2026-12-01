-- Tests for the MehloSkills window layout helpers in UI.lua and the
-- window settings in the Data.lua sanitizer. Written first: these fail
-- until the window layout code lands.
local ns2 = {}

local dataChunk = assert(loadfile("MehloSkills/Data.lua"), "cannot load MehloSkills/Data.lua")
dataChunk("MehloSkills", ns2)
assert(type(ns2.Skills) == "table", "Data.lua did not define ns.Skills")

-- UI.lua only touches SlashCmdList at load time, for the slash command.
_G.SlashCmdList = _G.SlashCmdList or {}
local uiChunk = assert(loadfile("MehloSkills/UI.lua"), "cannot load MehloSkills/UI.lua")
uiChunk("MehloSkills", ns2)
local SkillsUI = ns2.SkillsUI
local Skills = ns2.Skills

-- Marks up painted text so each paint call shows its tone and class.
local function mark(text, tone, class)
    return "<" .. tone .. (class and (":" .. class) or "") .. ">" .. text .. "</>"
end

-- A saved priest with a trainer visit, like the UI test's record, at level 20.
local SAVED_RECORD = {
    name = "Rook", surname = "Ash", class = "PRIEST", level = 20,
    trainer = { seen = 900, services = {
        { name = "Power Word: Fortitude", subText = "Rank 1", category = "available", level = 12, cost = 4200 },
        { name = "Flash Heal", subText = "Rank 2", category = "unavailable", level = 26, cost = 9100 },
    } },
}

local tests = {}

-- Sidebar row name: the plain name and surname before painting.
function tests.SidebarRowTextDefaultsAndSurname(ns, assert_eq)
    assert_eq(select(1, SkillsUI.SidebarRowText(nil)), "Unknown", "no record gives Unknown")
    assert_eq(select(2, SkillsUI.SidebarRowText(nil)), nil, "no record gives no surname")
    assert_eq(select(1, SkillsUI.SidebarRowText({})), "Unknown", "no name gives Unknown")
    assert_eq(select(1, SkillsUI.SidebarRowText({ name = "" })), "Unknown", "empty name gives Unknown")
    assert_eq(select(1, SkillsUI.SidebarRowText({ name = 42 })), "Unknown", "a non-string name gives Unknown")
    local bareName, bareSurname = SkillsUI.SidebarRowText({ name = "Rook", surname = "" })
    assert_eq(bareName, "Rook", "a bare name is kept")
    assert_eq(bareSurname, nil, "an empty surname is no surname")
    local name, surname = SkillsUI.SidebarRowText({ name = "Rook", surname = "Ash" })
    assert_eq(name, "Rook", "the name")
    assert_eq(surname, "Ash", "the surname")
end

-- Sidebar row line: two painted strings, name and trailing suffix.
function tests.SidebarRowLinePaintsRecordedRows(ns, assert_eq)
    local record = { name = "Mehlowyn", surname = "Plainstrider", class = "MAGE", level = 60 }
    local nameText, suffixText = SkillsUI.SidebarRowLine(record, false, true, mark)
    assert_eq(nameText, "<class:MAGE>Mehlowyn Plainstrider</>", "recorded row painted with the class tone")
    assert_eq(suffixText, "<grey> (60)</>", "the level trails in grey")
    local currentName, currentSuffix = SkillsUI.SidebarRowLine(record, true, true, mark)
    assert_eq(currentSuffix, "<grey> (60)</><grey> (you)</>", "the current marker comes last")
    assert_eq(currentName, "<class:MAGE>Mehlowyn Plainstrider</>", "the name is the same when current")
    local greyName, greySuffix = SkillsUI.SidebarRowLine({ name = "Solo" }, false, false, mark)
    assert_eq(greyName, "<grey>Solo</>", "an unrecorded row is grey")
    assert_eq(greySuffix, "", "no level, no suffix")
    local plainName, plainSuffix = SkillsUI.SidebarRowLine({ name = "Solo", level = 5 }, true, true)
    assert_eq(plainName, "Solo", "no paint leaves the name plain")
    assert_eq(plainSuffix, " (5) (you)", "no paint leaves the suffix plain")
end

function tests.SidebarRowLineHasNoToTrainCount(ns, assert_eq)
    local nameText, suffixText = SkillsUI.SidebarRowLine(SAVED_RECORD, true, true, mark)
    assert_eq(nameText, "<class:PRIEST>Rook Ash</>", "the saved record name")
    assert_eq(suffixText, "<grey> (20)</><grey> (you)</>",
        "the suffix is the level and the (you) only")
    _, suffixText = SkillsUI.SidebarRowLine(SAVED_RECORD, false, true, mark)
    assert_eq(suffixText, "<grey> (20)</>", "another character keeps only the level")
end

-- How much of the sidebar width the name may take.
function tests.SidebarNameWidthClampsToAvailable(ns, assert_eq)
    assert_eq(SkillsUI.SidebarNameWidth(80, 30, 100), 70, "the suffix room is cut away")
    assert_eq(SkillsUI.SidebarNameWidth(50, 30, 100), 50, "a short name keeps its width")
    assert_eq(SkillsUI.SidebarNameWidth(80, 200, 100), 0, "an overlong suffix leaves nothing")
    assert_eq(SkillsUI.SidebarNameWidth(nil, 30, 100), 70, "a missing name width is unbounded")
    assert_eq(SkillsUI.SidebarNameWidth(80, nil, 100), 80, "a missing suffix width costs nothing")
end

-- Anchor points for the saved window placement.
function tests.PlacementRecordAcceptsValidAnchors(ns, assert_eq)
    assert_eq(Skills.IsAnchorPoint("CENTER"), true, "CENTER is an anchor point")
    assert_eq(Skills.IsAnchorPoint("MIDDLE"), false, "MIDDLE is not")
    local placement = SkillsUI.PlacementRecord("TOPLEFT", "BOTTOMRIGHT", 12, -30)
    assert_eq(type(placement), "table", "a valid placement is a table")
    assert_eq(placement.point, "TOPLEFT", "the point")
    assert_eq(placement.relPoint, "BOTTOMRIGHT", "the relative point")
    assert_eq(placement.x, 12, "the x offset")
    assert_eq(placement.y, -30, "the y offset")
    assert_eq(SkillsUI.PlacementRecord("MIDDLE", "CENTER", 0, 0), nil, "a bad point name gives nil")
    assert_eq(SkillsUI.PlacementRecord("CENTER", "CENTER", 0 / 0, 0), nil, "a NaN x gives nil")
    assert_eq(SkillsUI.PlacementRecord("CENTER", "CENTER", 0, math.huge), nil, "an infinite y gives nil")
    assert_eq(SkillsUI.PlacementRecord("CENTER", "CENTER", "12", 0), nil, "a string x gives nil")
end

-- Saved window size, clamped to the screen and to sane bounds.
function tests.WindowSizeDefaultsAndClamps(ns, assert_eq)
    local function check(settings, sw, sh, w, h, msg)
        local gw, gh = SkillsUI.WindowSize(settings, sw, sh)
        assert_eq(gw, w, msg .. " width")
        assert_eq(gh, h, msg .. " height")
    end
    check(nil, 1920, 1080, 870, 520, "no settings gives the default")
    check({ windowWidth = 1000, windowHeight = 700 }, 1920, 1080, 1000, 700, "a saved size is kept")
    check({ windowWidth = 500, windowHeight = 300 }, 1920, 1080, 780, 520, "a small size clamps up to the minimum")
    check({ windowWidth = 3000, windowHeight = 3000 }, 1920, 1080, 1400, 1080,
        "a huge size clamps to the max and the screen")
    check({ windowWidth = 1000, windowHeight = 700 }, 900, 600, 900, 600, "the screen caps the window")
    check({ windowWidth = 1000, windowHeight = 700 }, 700, 500, 780, 520, "the minimum wins on a tiny screen")
    check({ windowWidth = "big", windowHeight = 0 / 0 }, 1920, 1080, 870, 520, "non-number values give the default")
    check("nope", 1920, 1080, 870, 520, "settings that is not a table gives the defaults")
end

-- Saved window placement, clamped to the screen.
function tests.WindowPlacementKeepsAValidSave(ns, assert_eq)
    local placement = SkillsUI.WindowPlacement(nil, 1920, 1080)
    assert_eq(placement.point, "CENTER", "no settings gives the default point")
    assert_eq(placement.relPoint, "CENTER", "no settings gives the default relative point")
    assert_eq(placement.x, 0, "no settings gives the default x")
    assert_eq(placement.y, 0, "no settings gives the default y")
    placement = SkillsUI.WindowPlacement(
        { windowPoint = { point = "TOPLEFT", relPoint = "CENTER", x = 12, y = -30 } }, 1920, 1080)
    assert_eq(placement.point, "TOPLEFT", "a saved point is kept")
    assert_eq(placement.x, 12, "a saved x is kept")
    assert_eq(placement.y, -30, "a saved y is kept")
    placement = SkillsUI.WindowPlacement(
        { windowPoint = { point = "TOPLEFT", relPoint = "CENTER", x = 5000, y = 0 } }, 1920, 1080)
    assert_eq(placement.point, "CENTER", "an offscreen x falls back to CENTER")
    placement = SkillsUI.WindowPlacement(
        { windowPoint = { point = "MIDDLE", relPoint = "CENTER", x = 0, y = 0 } }, 1920, 1080)
    assert_eq(placement.point, "CENTER", "a bad point falls back to CENTER")
end

-- The sanitizer keeps only sane window settings, and still defaults the rest.
function tests.EnsureDBKeepsWindowSettings(ns, assert_eq)
    local db = { settings = {
        windowWidth = 1000, windowHeight = 700,
        windowPoint = { point = "TOPLEFT", relPoint = "BOTTOMRIGHT", x = 12, y = -30, extra = true },
    } }
    Skills.EnsureDB(db)
    assert_eq(db.settings.windowWidth, 1000, "a good width is kept")
    assert_eq(db.settings.windowHeight, 700, "a good height is kept")
    local point = db.settings.windowPoint
    assert_eq(point.point, "TOPLEFT", "the point is kept")
    assert_eq(point.relPoint, "BOTTOMRIGHT", "the relative point is kept")
    assert_eq(point.x, 12, "the x is kept")
    assert_eq(point.y, -30, "the y is kept")
    assert_eq(point.extra, nil, "only point, relPoint, x and y are kept")
    Skills.EnsureDB(db)
    assert_eq(db.settings.windowWidth, 1000, "the width survives a second pass")
    assert_eq(db.settings.windowHeight, 700, "the height survives a second pass")
    assert_eq(db.settings.windowPoint.point, "TOPLEFT", "the point survives a second pass")
end

function tests.EnsureDBDropsBadWindowSettings(ns, assert_eq)
    local db = { settings = { windowWidth = "big", windowHeight = -5,
        windowPoint = { point = "MIDDLE", relPoint = "CENTER", x = 0, y = 0 } } }
    Skills.EnsureDB(db)
    assert_eq(db.settings.windowWidth, nil, "a non-number width is dropped")
    assert_eq(db.settings.windowHeight, nil, "a negative height is dropped")
    assert_eq(db.settings.windowPoint, nil, "a bad point name is dropped")
    db = { settings = { windowWidth = 0 / 0, windowHeight = math.huge,
        windowPoint = { point = "CENTER", relPoint = "CENTER", x = 0 / 0, y = 0 } } }
    Skills.EnsureDB(db)
    assert_eq(db.settings.windowWidth, nil, "a NaN width is dropped")
    assert_eq(db.settings.windowHeight, nil, "an infinite height is dropped")
    assert_eq(db.settings.windowPoint, nil, "a non-finite offset is dropped")
    db = { settings = { windowWidth = 0, windowHeight = 0 } }
    Skills.EnsureDB(db)
    assert_eq(db.settings.windowWidth, nil, "a zero width is dropped")
    assert_eq(db.settings.windowHeight, nil, "a zero height is dropped")
    db = {}
    Skills.EnsureDB(db)
    assert_eq(db.settings.sort, "level", "sort still defaults to level")
    assert_eq(db.settings.group, "school", "group still defaults to school")
    assert_eq(db.settings.showRotation, true, "showRotation still defaults to true")
end

-- A full round trip through a saved file keeps the window settings.
function tests.WindowSettingsSurviveAFileReload(ns, assert_eq)
    local reload = loadfile("tests/bags_roundtrip.lua")()
    local db = { settings = {
        windowWidth = 1000, windowHeight = 700,
        windowPoint = { point = "TOPLEFT", relPoint = "BOTTOMRIGHT", x = 12, y = -30 },
    } }
    Skills.EnsureDB(db)
    db = reload(db)
    Skills.EnsureDB(db)
    local settings = db.settings
    assert_eq(settings.windowWidth, 1000, "the width survives the file reload")
    assert_eq(settings.windowHeight, 700, "the height survives the file reload")
    assert_eq(settings.windowPoint.point, "TOPLEFT", "the point survives the file reload")
    assert_eq(settings.windowPoint.x, 12, "the x survives the file reload")
    assert_eq(settings.windowPoint.y, -30, "the y survives the file reload")
end

-- Geometry: the pane widths for a frame width, and the bottom bars' room.
function tests.GeometryAndListBottomOffset(ns, assert_eq)
    local g = SkillsUI.Geometry(780)
    assert_eq(g.frame, 780, "frame at 780")
    assert_eq(g.sidebar, 200, "sidebar 200")
    assert_eq(g.detail, 245, "detail 245")
    assert_eq(g.list, 285, "list = 780 - 200 - 245 - 50")
    assert_eq(g.insets, 50, "insets 50")
    assert_eq(SkillsUI.Geometry(870).list, 375, "list at the default width")
    assert_eq(SkillsUI.Geometry(600).frame, 780, "below the minimum clamps to 780")
    assert_eq(SkillsUI.Geometry(nil).frame, 870, "nil gives the default width")
    assert_eq(SkillsUI.ListBottomOffset("Trainer", true), 32, "24 px bar plus an 8 px gap")
    assert_eq(SkillsUI.ListBottomOffset("Spells", false, "ok"), 88, "80 px strip plus an 8 px gap")
end

return tests
