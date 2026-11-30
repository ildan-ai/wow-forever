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

return tests
