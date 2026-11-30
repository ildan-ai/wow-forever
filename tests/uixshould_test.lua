local ns = ...
local tests = {}
local UI = ns.UI
assert(UI, "MehloBags/UI.lua must be loaded by ui_test.lua first")

function tests.ShowsBoEMarkBindOnEquip(ns, assert_eq)
    assert_eq(UI.ShowsBoEMark(4, "INVTYPE_FEET", true, 2), true, "unbound BoE gear gets the mark")
end

function tests.ShowsBoEMarkNoBinding(ns, assert_eq)
    assert_eq(UI.ShowsBoEMark(4, "INVTYPE_FEET", true, 0), false, "a white item with no bind line")
end

function tests.ShowsBoEMarkBindOnPickup(ns, assert_eq)
    assert_eq(UI.ShowsBoEMark(4, "INVTYPE_FEET", true, 1), false, "bind on pickup never marks")
end

function tests.ShowsBoEMarkBindOnUse(ns, assert_eq)
    assert_eq(UI.ShowsBoEMark(4, "INVTYPE_FEET", true, 3), false, "bind on use never marks")
end

function tests.ShowsBoEMarkAlreadyBound(ns, assert_eq)
    assert_eq(UI.ShowsBoEMark(4, "INVTYPE_FEET", false, 2), false, "a bound BoE gets no mark")
end

function tests.ShowsBoEMarkUnknownUnbound(ns, assert_eq)
    assert_eq(UI.ShowsBoEMark(4, "INVTYPE_FEET", nil, 2), false, "unknown bound status never marks")
end

function tests.ShowsBoEMarkBindTypeNil(ns, assert_eq)
    assert_eq(UI.ShowsBoEMark(4, "INVTYPE_FEET", true, nil), false, "uncached item never marks")
end

function tests.ShowsBoEMarkTradeGoods(ns, assert_eq)
    assert_eq(UI.ShowsBoEMark(7, "", true, 2), false, "unbound trade goods are not BoE gear")
end

function tests.ShowsBoEMarkStringBindType(ns, assert_eq)
    assert_eq(UI.ShowsBoEMark(4, "INVTYPE_FEET", true, "2"), false, "a non-number bindType never marks")
end

function tests.GridColumnsCappedAtTwelve(ns, assert_eq)
    local UI = ns.UI
    local columns, stride = UI.GridColumns(700, 37, 12)
    assert_eq(columns, 12, "capped at twelve columns")
    assert_eq(stride, 700 / 12, "capped stride shares the leftover width")
    columns, stride = UI.GridColumns(400, 40, 12)
    assert_eq(columns, 10, "under the cap nothing changes")
    assert_eq(stride, 40, "under the cap the stride stays the button size")
    columns, stride = UI.GridColumns(700, 37)
    assert_eq(columns, 18, "no cap given keeps the old behavior")
    columns, stride = UI.GridColumns(nil, 37, 12)
    assert_eq(columns, 8, "no measurement keeps eight columns")
    assert_eq(stride, 37, "no measurement keeps the button-size stride")
    columns, stride = UI.GridColumns(0, 37, 6)
    assert_eq(columns, 6, "the cap also limits the unmeasured default")
end

function tests.MaxColumnsIsTwelve(ns, assert_eq)
    assert_eq(ns.UI.MaxColumns(), 12, "the grid caps at twelve columns")
end

function tests.WindowWidthFitsTheGrid(ns, assert_eq)
    local UI = ns.UI
    assert_eq(UI.WindowWidth(12) > 170 + 12 * 40, true,
        "twelve columns leave room for the character column")
    assert_eq(UI.WindowWidth(8) < UI.WindowWidth(12), true,
        "fewer columns make a narrower window")
    for n = 1, 11 do
        assert_eq(UI.WindowWidth(n + 1) - UI.WindowWidth(n), 40,
            "column " .. n .. " to " .. (n + 1) .. " adds one cell of 40")
    end
end

function tests.WindowAnchorIsBottomRight(ns, assert_eq)
    local anchor = ns.UI.WindowAnchor()
    assert_eq(anchor.point, "BOTTOMRIGHT", "anchored by its bottom right corner")
    assert_eq(anchor.relPoint, "BOTTOMRIGHT", "to the parent's bottom right corner")
    assert_eq(type(anchor.x), "number", "x is a number")
    assert_eq(anchor.x <= 0, true, "x is zero or negative")
    assert_eq(anchor.y > 0, true, "y is positive, above the action bars")
    assert_eq(anchor.point ~= "CENTER", true, "not the screen centre")
end

return tests
