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

function tests.CountTextPlainBelowAThousand(ns, assert_eq)
    local UI = ns.UI
    assert_eq(UI.CountText(0), "0", "zero shows as plain text")
    assert_eq(UI.CountText(12), "12", "twelve shows as plain text")
    assert_eq(UI.CountText(999), "999", "nine hundred ninety-nine stays plain")
end

function tests.CountTextSeparatesWithTheClientFunction(ns, assert_eq)
    local UI = ns.UI
    local previous = _G.BreakUpLargeNumbers
    _G.BreakUpLargeNumbers = function(n)
        assert_eq(type(n), "number", "the client function gets a number")
        local text = tostring(n)
        return text:sub(1, #text - 3) .. "," .. text:sub(#text - 2)
    end
    assert_eq(UI.CountText(1113), "1,113", "the client function separates thousands")
    assert_eq(UI.CountText(999), "999", "small counts skip the client function")
    if previous == nil then
        _G.BreakUpLargeNumbers = nil
    else
        _G.BreakUpLargeNumbers = previous
    end
end

function tests.CountTextPlainWhenFunctionAbsent(ns, assert_eq)
    local UI = ns.UI
    local previous = _G.BreakUpLargeNumbers
    _G.BreakUpLargeNumbers = nil
    assert_eq(UI.CountText(1113), "1113", "no client function leaves the count plain")
    assert_eq(UI.CountText(23456), "23456", "big counts stay plain without the function")
    if previous == nil then
        _G.BreakUpLargeNumbers = nil
    else
        _G.BreakUpLargeNumbers = previous
    end
end

function tests.AbbreviatesCountFromAThousand(ns, assert_eq)
    local UI = ns.UI
    assert_eq(UI.AbbreviatesCount(999), false, "nine hundred ninety-nine is not abbreviated")
    assert_eq(UI.AbbreviatesCount(1000), true, "one thousand is abbreviated")
    assert_eq(UI.AbbreviatesCount(1113), true, "one thousand one hundred thirteen is abbreviated")
    assert_eq(UI.AbbreviatesCount(nil), false, "a nil count is not abbreviated")
    assert_eq(UI.AbbreviatesCount("5"), false, "a string count is not abbreviated")
end

function tests.SearchHintText(ns, assert_eq)
    local UI = ns.UI
    assert_eq(UI.SearchHint(), "Search, try linen", "the empty box shows the example hint")
end

function tests.SearchEmptyTextOnlyWhenNothingMatches(ns, assert_eq)
    local UI = ns.UI
    assert_eq(UI.SearchEmptyText("linen", 0), "No items match", "no matches explain themselves")
    assert_eq(UI.SearchEmptyText("linen", nil), "No items match", "a nil result count means no matches")
    assert_eq(UI.SearchEmptyText("", 0), "", "an empty query shows nothing")
    assert_eq(UI.SearchEmptyText(nil, 0), "", "a nil query shows nothing")
    assert_eq(UI.SearchEmptyText("linen", 3), "", "matches replace the empty text")
end

function tests.SearchSectionsGroupByPlaceInOrder(ns, assert_eq)
    local UI = ns.UI
    local results = {
        { name = "Bank Cloth", where = "bank", itemID = 2, link = "link2", count = 4 },
        { name = "Mail Cloth", where = "mail", itemID = 3, link = "link3", count = 6 },
        { name = "Bag Cloth", where = "bags", itemID = 1, link = "link1", count = 12 },
        { name = "Other Bag Cloth", where = "bags", itemID = 5, count = 1 },
    }
    local sections = UI.SearchSections(results)
    assert_eq(#sections, 3, "three places hold results")
    assert_eq(sections[1].where, "bags", "bags come first")
    assert_eq(sections[1].label, "Bags", "the bags section is labeled Bags")
    assert_eq(#sections[1].entries, 2, "both bag entries stay")
    assert_eq(sections[1].entries[1].itemID, 1, "the first bag entry keeps its item")
    assert_eq(sections[1].entries[1].count, 12, "the first bag entry keeps its count")
    assert_eq(sections[1].entries[1].link, "link1", "the first bag entry keeps its link")
    assert_eq(sections[1].entries[2].itemID, 5, "the second bag entry keeps its item")
    assert_eq(sections[1].entries[2].count, 1, "the second bag entry keeps its count")
    assert_eq(sections[1].entries[2].link, nil, "a missing link stays missing")
    assert_eq(sections[2].where, "bank", "bank comes second")
    assert_eq(sections[2].label, "Bank", "the bank section is labeled Bank")
    assert_eq(#sections[2].entries, 1, "the bank holds one entry")
    assert_eq(sections[3].where, "mail", "mail comes last")
    assert_eq(sections[3].label, "Mail", "the mail section is labeled Mail")
    assert_eq(#sections[3].entries, 1, "the mail holds one entry")
end

function tests.SearchSectionsSkipEmptyPlacesAndUnknown(ns, assert_eq)
    local UI = ns.UI
    local sections = UI.SearchSections({
        { name = "Mail Cloth", where = "mail", itemID = 3, count = 6 },
        { name = "Worn Cloth", where = "equipped", itemID = 9, count = 1 },
    })
    assert_eq(#sections, 1, "only the mail holds results")
    assert_eq(sections[1].where, "mail", "the mail section survives")
    assert_eq(sections[1].label, "Mail", "the mail section is labeled Mail")
    assert_eq(#sections[1].entries, 1, "only the mail entry stays")
    assert_eq(sections[1].entries[1].itemID, 3, "the equipped result is dropped")
    assert_eq(#UI.SearchSections({}), 0, "no results give no sections")
    assert_eq(#UI.SearchSections(nil), 0, "a nil argument gives no sections")
    assert_eq(#UI.SearchSections("linen"), 0, "a non-table argument gives no sections")
end

function tests.SearchSectionsTooltipLine(ns, assert_eq)
    local UI = ns.UI
    local results = {
        { name = "Mehl On", where = "bags", itemID = 1, count = 12 },
    }
    local sections = UI.SearchSections(results)
    assert_eq(sections[1].entries[1].tooltipLine, "Mehl On (bags 12)",
        "the tooltip line names the place and the count")
    local previous = _G.BreakUpLargeNumbers
    _G.BreakUpLargeNumbers = function(n)
        local text = tostring(n)
        return text:sub(1, #text - 3) .. "," .. text:sub(#text - 2)
    end
    sections = UI.SearchSections({
        { name = "Mehl On", where = "bags", itemID = 1, count = 1113 },
    })
    assert_eq(sections[1].entries[1].tooltipLine, "Mehl On (bags 1,113)",
        "the tooltip line separates big counts")
    if previous == nil then
        _G.BreakUpLargeNumbers = nil
    else
        _G.BreakUpLargeNumbers = previous
    end
end

function tests.RowTooltipAnchorIsLeft(ns, assert_eq)
    local UI = ns.UI
    assert_eq(UI.RowTooltipAnchor(), "ANCHOR_LEFT", "the row tooltip opens to the left, outside the window")
end

function tests.MaxSectionsIsFive(ns, assert_eq)
    local UI = ns.UI
    assert_eq(UI.MaxSections(), 5, "the All view can stack five sections")
    local record = { bagSlots = { bags = 16, reagent = 4, keyring = 32 } }
    assert_eq(#UI.AllSections(record), UI.MaxSections(), "the fullest record matches the cap")
end

function tests.AllSectionsSplitsTheBagGroups(ns, assert_eq)
    local UI = ns.UI
    local record = { bagSlots = { bags = 16, reagent = 4, keyring = 32 } }
    local sections = UI.AllSections(record)
    local labels = { "Bags", "Reagent bag", "Keyring", "Bank", "Mail" }
    local groups = { "bags", "reagent", "keyring", nil, nil }
    local views = { "Bags", "Bags", "Bags", "Bank", "Mail" }
    assert_eq(#sections, 5, "three bag groups plus bank and mail")
    for i = 1, 5 do
        assert_eq(sections[i].label, labels[i], "section " .. i .. " label")
        assert_eq(sections[i].group, groups[i], "section " .. i .. " group")
        assert_eq(sections[i].view, views[i], "section " .. i .. " view")
    end
end

function tests.AllSectionsSkipsAbsentGroups(ns, assert_eq)
    local UI = ns.UI
    local sections = UI.AllSections({ bagSlots = { bags = 16 } })
    assert_eq(#sections, 3, "only the bags group gives three sections")
    assert_eq(sections[1].label, "Bags", "the bags section stays")
    assert_eq(sections[1].group, "bags", "the bags section keeps its group")
    assert_eq(sections[1].view, "Bags", "the bags section keeps its view")
    assert_eq(sections[2].label, "Bank", "bank follows")
    assert_eq(sections[3].label, "Mail", "mail follows bank")
    sections = UI.AllSections({ bagSlots = { bags = 16, reagent = 0 } })
    assert_eq(#sections, 3, "a zero-slot group has no section")
    assert_eq(sections[1].label, "Bags", "only the bags group shows")
end

function tests.AllSectionsOldSaveKeepsOneBagsSection(ns, assert_eq)
    local UI = ns.UI
    local sections = UI.AllSections({ bagSlots = {} })
    assert_eq(#sections, 3, "an empty bagSlots still gives three sections")
    assert_eq(sections[1].label, "Bags", "the single bags section stays")
    assert_eq(sections[1].group, nil, "the single bags section has no group")
    assert_eq(sections[1].view, "Bags", "the single bags section keeps its view")
    assert_eq(sections[2].label, "Bank", "bank follows")
    assert_eq(sections[3].label, "Mail", "mail follows bank")

    sections = UI.AllSections({})
    assert_eq(#sections, 3, "a record with no bagSlots gives three sections")
    assert_eq(sections[1].label, "Bags", "the single bags section stays")
    assert_eq(sections[1].group, nil, "the single bags section has no group")

    sections = UI.AllSections(nil)
    assert_eq(#sections, 3, "a nil record gives three sections")
    assert_eq(sections[1].label, "Bags", "the single bags section stays")
    assert_eq(sections[1].group, nil, "the single bags section has no group")
    assert_eq(sections[2].label, "Bank", "bank follows")
    assert_eq(sections[3].label, "Mail", "mail follows bank")
end

return tests
