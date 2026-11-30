-- Tests for the saved window fields on db.settings: windowWidth,
-- windowHeight and windowPoint, plus the Data.IsAnchorPoint helper.
local tests = {}

local function makeDB(settings)
    return {
        characters = {},
        settings = settings or {},
    }
end

local function makeValidPoint()
    return {
        point = "TOPLEFT",
        relPoint = "TOPLEFT",
        x = 12,
        y = -30,
    }
end

function tests.WindowFieldsDefaultToNil(ns, assert_eq)
    local Data = ns.Data
    local db = Data.EnsureDB(nil)
    assert_eq(db.settings.windowWidth, nil, "default windowWidth is nil")
    assert_eq(db.settings.windowHeight, nil, "default windowHeight is nil")
    assert_eq(db.settings.windowPoint, nil, "default windowPoint is nil")
end

function tests.ValidWindowFieldsSurvive(ns, assert_eq)
    local Data = ns.Data
    local db = makeDB({
        windowWidth = 700,
        windowHeight = 800,
        windowPoint = makeValidPoint(),
    })
    db = Data.EnsureDB(db)
    assert_eq(db.settings.windowWidth, 700, "windowWidth kept")
    assert_eq(db.settings.windowHeight, 800, "windowHeight kept")
    local point = db.settings.windowPoint
    assert_eq(point.point, "TOPLEFT", "point kept")
    assert_eq(point.relPoint, "TOPLEFT", "relPoint kept")
    assert_eq(point.x, 12, "x kept")
    assert_eq(point.y, -30, "y kept")
end

function tests.WindowFieldsTwoLoadsAreStable(ns, assert_eq)
    local Data = ns.Data
    local valid = makeDB({
        windowWidth = 700,
        windowHeight = 800,
        windowPoint = makeValidPoint(),
    })
    local once = Data.EnsureDB(valid)
    local onceWidth = once.settings.windowWidth
    local onceHeight = once.settings.windowHeight
    local oncePoint = once.settings.windowPoint.point
    local onceRelPoint = once.settings.windowPoint.relPoint
    local onceX = once.settings.windowPoint.x
    local onceY = once.settings.windowPoint.y
    local twice = Data.EnsureDB(Data.EnsureDB(valid))
    assert_eq(twice.settings.windowWidth, onceWidth, "width stable across two loads")
    assert_eq(twice.settings.windowHeight, onceHeight, "height stable across two loads")
    assert_eq(twice.settings.windowPoint.point, oncePoint, "point stable across two loads")
    assert_eq(twice.settings.windowPoint.relPoint, onceRelPoint, "relPoint stable across two loads")
    assert_eq(twice.settings.windowPoint.x, onceX, "x stable across two loads")
    assert_eq(twice.settings.windowPoint.y, onceY, "y stable across two loads")

    local corrupted = makeDB({
        windowWidth = "700",
        windowHeight = true,
        windowPoint = "x",
    })
    local corruptedOnce = Data.EnsureDB(corrupted)
    local onceCorruptedWidth = corruptedOnce.settings.windowWidth
    local onceCorruptedHeight = corruptedOnce.settings.windowHeight
    local onceCorruptedPoint = corruptedOnce.settings.windowPoint
    local corruptedTwice = Data.EnsureDB(Data.EnsureDB(corrupted))
    assert_eq(corruptedTwice.settings.windowWidth, nil, "corrupted width stays nil after two loads")
    assert_eq(corruptedTwice.settings.windowWidth, onceCorruptedWidth, "width two passes equals one pass")
    assert_eq(corruptedTwice.settings.windowHeight, nil, "corrupted height stays nil after two loads")
    assert_eq(corruptedTwice.settings.windowHeight, onceCorruptedHeight, "height two passes equals one pass")
    assert_eq(corruptedTwice.settings.windowPoint, nil, "corrupted point stays nil after two loads")
    assert_eq(corruptedTwice.settings.windowPoint, onceCorruptedPoint, "point two passes equals one pass")
end

function tests.CorruptedWindowSizeIsDropped(ns, assert_eq)
    local Data = ns.Data
    local badValues = {
        ["a string"] = "700",
        ["true"] = true,
        ["a table"] = {},
        ["zero"] = 0,
        ["a negative"] = -5,
        ["NaN"] = 0 / 0,
        ["infinity"] = math.huge,
        ["negative infinity"] = -math.huge,
    }
    for name, value in pairs(badValues) do
        local db = makeDB({ windowWidth = value })
        db = Data.EnsureDB(db)
        assert_eq(db.settings.windowWidth, nil, "windowWidth " .. name .. " is dropped")

        local dbHeight = makeDB({ windowHeight = value })
        dbHeight = Data.EnsureDB(dbHeight)
        assert_eq(dbHeight.settings.windowHeight, nil, "windowHeight " .. name .. " is dropped")
    end
end

function tests.CorruptedWindowPointIsDropped(ns, assert_eq)
    local Data = ns.Data
    local badPoints = {
        ["a string"] = "x",
        ["a number"] = 5,
        ["an empty table"] = {},
        ["an unknown point name"] = { point = "MIDDLE", relPoint = "TOPLEFT", x = 1, y = 1 },
        ["a non-string point"] = { point = 5, relPoint = "TOPLEFT", x = 1, y = 1 },
        ["a missing relPoint"] = { point = "TOPLEFT", x = 1, y = 1 },
        ["a string x"] = { point = "TOPLEFT", relPoint = "TOPLEFT", x = "3", y = 1 },
        ["an infinite y"] = { point = "TOPLEFT", relPoint = "TOPLEFT", x = 1, y = math.huge },
        ["a NaN x"] = { point = "TOPLEFT", relPoint = "TOPLEFT", x = 0 / 0, y = 1 },
        ["a NaN point name"] = { point = 0 / 0, relPoint = "TOPLEFT", x = 1, y = 1 },
        ["a table point name"] = { point = {}, relPoint = "TOPLEFT", x = 1, y = 1 },
    }
    for name, point in pairs(badPoints) do
        local db = makeDB({ windowPoint = point })
        db = Data.EnsureDB(db)
        assert_eq(db.settings.windowPoint, nil, "windowPoint with " .. name .. " is dropped")
    end
end

function tests.WindowPointExtraKeysAreDropped(ns, assert_eq)
    local Data = ns.Data
    local point = makeValidPoint()
    point.junk = true
    local db = makeDB({ windowPoint = point })
    db = Data.EnsureDB(db)
    local saved = db.settings.windowPoint
    assert_eq(saved ~= point, true, "the saved point is a fresh table, not the input")
    assert_eq(saved.junk, nil, "the extra key is dropped")
    assert_eq(saved.point, "TOPLEFT", "point kept on rebuild")
    assert_eq(saved.relPoint, "TOPLEFT", "relPoint kept on rebuild")
    assert_eq(saved.x, 12, "x kept on rebuild")
    assert_eq(saved.y, -30, "y kept on rebuild")
end

function tests.IsAnchorPointAcceptsOnlyTheNineNames(ns, assert_eq)
    local Data = ns.Data
    local valid = { "TOPLEFT", "TOP", "TOPRIGHT", "LEFT", "CENTER", "RIGHT", "BOTTOMLEFT", "BOTTOM", "BOTTOMRIGHT" }
    for _, name in ipairs(valid) do
        assert_eq(Data.IsAnchorPoint(name), true, name .. " is an anchor point")
    end
    local invalid = { "topleft", "MIDDLE", "", 5, {} }
    for _, value in ipairs(invalid) do
        assert_eq(Data.IsAnchorPoint(value), false, tostring(value) .. " is not an anchor point")
    end
    assert_eq(Data.IsAnchorPoint(nil), false, "nil is not an anchor point")
    assert_eq(Data.IsAnchorPoint(0 / 0), false, "NaN is not an anchor point")
end

function tests.WindowFieldsDoNotDisturbOtherSettings(ns, assert_eq)
    local Data = ns.Data
    local db = makeDB({
        showEmpty = false,
        showEmptyDefaultOn = true,
        replaceBags = true,
        windowWidth = "bad",
    })
    db = Data.EnsureDB(db)
    assert_eq(db.settings.showEmpty, false, "showEmpty stays false")
    assert_eq(db.settings.replaceBags, true, "replaceBags stays true")
    assert_eq(db.settings.windowWidth, nil, "the corrupted windowWidth becomes nil")
end

return tests
