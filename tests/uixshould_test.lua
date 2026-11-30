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

local function makeSortContainer()
    local calls = { sortBags = 0, sortBankBags = 0 }
    local container = {}
    container.SortBags = function() calls.sortBags = calls.sortBags + 1 end
    container.SortBankBags = function() calls.sortBankBags = calls.sortBankBags + 1 end
    return container, calls
end

function tests.SortActionShowsForTheCurrentCharactersBags(ns, assert_eq)
    local UI = ns.UI
    local action = UI.SortAction({ isCurrent = true, view = "Bags" })
    assert_eq(action.show, true, "the bags view shows the sort button")
    assert_eq(action.enabled, true, "the sort button is enabled outside combat")
    assert_eq(action.call, "SortBags", "the bags view sorts the bags")
end

function tests.SortActionDisabledInCombat(ns, assert_eq)
    local UI = ns.UI
    local action = UI.SortAction({ isCurrent = true, view = "Bags", inCombat = true })
    assert_eq(action.show, true, "the sort button still shows in combat")
    assert_eq(action.enabled, false, "the sort button is disabled in combat")
    assert_eq(action.call, "SortBags", "the call is still known in combat")
end

function tests.SortActionBankNeedsTheBankOpen(ns, assert_eq)
    local UI = ns.UI
    local action = UI.SortAction({ isCurrent = true, view = "Bank", bankOpen = true })
    assert_eq(action.show, true, "an open bank shows the sort button")
    assert_eq(action.call, "SortBankBags", "the bank view sorts the bank bags")
    action = UI.SortAction({ isCurrent = true, view = "Bank", bankOpen = false })
    assert_eq(action.show, false, "a closed bank hides the sort button")
    assert_eq(action.call, nil, "a closed bank gives no call")
    action = UI.SortAction({ isCurrent = true, view = "Bank" })
    assert_eq(action.show, false, "a nil bankOpen hides the sort button")
    assert_eq(action.call, nil, "a nil bankOpen gives no call")
    action = UI.SortAction({ isCurrent = true, view = "Bank", bankOpen = "yes" })
    assert_eq(action.show, false, "a string bankOpen is not the boolean true")
    assert_eq(action.call, nil, "a string bankOpen gives no call")
end

function tests.SortActionNeverForAnotherCharacter(ns, assert_eq)
    local UI = ns.UI
    for _, isCurrent in ipairs({ false, nil, "yes" }) do
        local action = UI.SortAction({ isCurrent = isCurrent, view = "Bags" })
        assert_eq(action.show, false, "bags hide for isCurrent " .. tostring(isCurrent))
        assert_eq(action.enabled, false, "bags disabled for isCurrent " .. tostring(isCurrent))
        assert_eq(action.call, nil, "bags give no call for isCurrent " .. tostring(isCurrent))
        action = UI.SortAction({ isCurrent = isCurrent, view = "Bank", bankOpen = true })
        assert_eq(action.show, false, "bank hides for isCurrent " .. tostring(isCurrent))
        assert_eq(action.enabled, false, "bank disabled for isCurrent " .. tostring(isCurrent))
        assert_eq(action.call, nil, "bank gives no call for isCurrent " .. tostring(isCurrent))
    end
end

function tests.SortActionHiddenOnOtherViewsAndSearch(ns, assert_eq)
    local UI = ns.UI
    local action = UI.SortAction({ isCurrent = true, view = "all" })
    assert_eq(action.show, false, "the all view hides the sort button")
    action = UI.SortAction({ isCurrent = true, view = "Mail" })
    assert_eq(action.show, false, "the mail view hides the sort button")
    action = UI.SortAction({ isCurrent = true, view = "Bags", searching = true })
    assert_eq(action.show, false, "a search hides the sort button")
    action = UI.SortAction("not a table")
    assert_eq(action.show, false, "a non-table context hides the sort button")
end

function tests.SortTipSaysWhatItDoes(ns, assert_eq)
    local UI = ns.UI
    assert_eq(UI.SortTip("SortBags"), "Sort the items in your bags.", "the bags tip")
    assert_eq(UI.SortTip("SortBankBags"), "Sort the items in your bank.", "the bank tip")
    assert_eq(UI.SortTip("SomethingElse"), "", "an unknown call gets no tip")
end

function tests.SortNowCallsTheMatchingSort(ns, assert_eq)
    local UI = ns.UI
    local container, calls = makeSortContainer()
    local ok = UI.SortNow({ isCurrent = true, view = "Bags" }, container)
    assert_eq(ok, true, "the bags sort runs")
    assert_eq(calls.sortBags, 1, "SortBags runs once")
    assert_eq(calls.sortBankBags, 0, "SortBankBags does not run")
    container, calls = makeSortContainer()
    ok = UI.SortNow({ isCurrent = true, view = "Bank", bankOpen = true }, container)
    assert_eq(ok, true, "the bank sort runs")
    assert_eq(calls.sortBankBags, 1, "SortBankBags runs once")
    assert_eq(calls.sortBags, 0, "SortBags does not run")
end

function tests.SortNowNeverSortsAnotherCharacterOrInCombat(ns, assert_eq)
    local UI = ns.UI
    local container, calls = makeSortContainer()
    assert_eq(UI.SortNow({ isCurrent = false, view = "Bags" }, container), false,
        "another character's view never sorts")
    assert_eq(calls.sortBags, 0, "no sort ran for another character")
    assert_eq(calls.sortBankBags, 0, "no bank sort ran for another character")
    container, calls = makeSortContainer()
    assert_eq(UI.SortNow({ isCurrent = true, view = "Bags", inCombat = true }, container), false,
        "combat blocks the sort")
    assert_eq(calls.sortBags, 0, "no sort ran in combat")
    container, calls = makeSortContainer()
    assert_eq(UI.SortNow({ isCurrent = true, view = "Bank" }, container), false,
        "a closed bank never sorts")
    assert_eq(calls.sortBags, 0, "no bags sort ran for a closed bank")
    assert_eq(calls.sortBankBags, 0, "no bank sort ran for a closed bank")
end

function tests.SortNowSurvivesMissingFunctions(ns, assert_eq)
    local UI = ns.UI
    assert_eq(UI.SortNow({ isCurrent = true, view = "Bags" }, nil), false,
        "a missing container never sorts")
    assert_eq(UI.SortNow({ isCurrent = true, view = "Bags" }, {}), false,
        "a container without sort functions never sorts")
    assert_eq(UI.SortNow({ isCurrent = true, view = "Bags" }, { SortBags = "x" }), false,
        "a non-function SortBags never sorts")
end

-- Window-state tests: the window must exist before they run, and the fake
-- frame's Show/Hide do nothing while IsShown answers with itself, never the
-- boolean true.

-- Load the secure fixture once: it stubs the globals the refresh needs,
-- runs the body, restores everything, and rethrows any error.
local withFixture = loadfile("tests/uisecure_fixture.lua")()

-- Build the window through Toggle when the fake frame is not there yet,
-- then run body under the fixture; inCombat seeds the lockdown answer.
local function withWindow(ns, inCombat, body)
    if _G.MehloBagsFrame == nil then
        ns.UI.Toggle()
    end
    withFixture(ns, inCombat == true, false, body)
end

function tests.IsShownIsStrictlyBoolean(ns, assert_eq)
    local UI = ns.UI
    withWindow(ns, false, function()
        assert_eq(UI.IsShown(), false, "the fake frame is never strictly shown")
    end)
end

function tests.OpenForRemembersTheReasonAndSelectsTheView(ns, assert_eq)
    local UI = ns.UI
    withWindow(ns, false, function()
        assert_eq(UI.OpenFor("bank", "Bank"), true, "out of combat the window opens")
        assert_eq(UI.OpenedFor(), "bank", "the reason is remembered")
        assert_eq(UI.SelectedView(), "Bank", "the view is selected")
        assert_eq(UI.CloseFor("bank"), true, "closing for its own reason works")
        assert_eq(UI.OpenedFor(), nil, "closing forgets the reason")
        UI.SelectView("Bags")
    end)
end

function tests.OpenForNeverOpensInCombat(ns, assert_eq)
    local UI = ns.UI
    withWindow(ns, true, function()
        local viewBefore = UI.SelectedView()
        assert_eq(UI.OpenFor("mail", "Bags"), false, "combat blocks the open")
        assert_eq(UI.OpenedFor(), nil, "a blocked open remembers nothing")
        assert_eq(UI.SelectedView(), viewBefore, "a blocked open keeps the view")
    end)
end

function tests.CloseForOnlyClosesItsOwnOpen(ns, assert_eq)
    local UI = ns.UI
    withWindow(ns, false, function()
        assert_eq(UI.OpenFor("mail", "Bags"), true, "the window opens for mail")
        assert_eq(UI.CloseFor("merchant"), false, "another reason cannot close")
        assert_eq(UI.OpenedFor(), "mail", "the window stays open for mail")
        assert_eq(UI.CloseFor("mail"), true, "its own reason closes")
        UI.CloseFor("mail")
        UI.SelectView("Bags")
    end)
end

function tests.DeferredCloseRunsWhenCombatEnds(ns, assert_eq)
    local UI = ns.UI
    withWindow(ns, false, function()
        assert_eq(UI.OpenFor("mail", "Bags"), true, "the window opens for mail")
        -- A foreign reason marks no pending close: combat end leaves
        -- the window open for mail.
        UI.CloseWhenOutOfCombat("merchant")
        UI.OnCombatEnd()
        assert_eq(UI.OpenedFor(), "mail",
            "a foreign deferred close does nothing")
        -- Its own reason is deferred: nothing hides until combat ends.
        UI.CloseWhenOutOfCombat("mail")
        assert_eq(UI.OpenedFor(), "mail", "the deferred close waits")
        UI.OnCombatEnd()
        assert_eq(UI.OpenedFor(), nil, "combat end runs the pending close")
        UI.CloseFor("mail")
        UI.SelectView("Bags")
    end)
end

function tests.SearchShownCountReflectsWhatIsDrawn(ns, assert_eq)
    local UI = ns.UI
    assert_eq(UI.SearchShownCount(UI.SearchSections({})), 0,
        "no sections count nothing")
    assert_eq(UI.SearchShownCount(nil), 0, "a nil argument counts nothing")
    local results = {
        { name = "A", where = "bags", itemID = 1, count = 2 },
        { name = "A", where = "bank", itemID = 2, count = 3 },
        { name = "A", where = "bank", itemID = 3, count = 1 },
    }
    assert_eq(UI.SearchShownCount(UI.SearchSections(results)), 3,
        "every drawn entry counts")
    local equippedResults = {
        { name = "A", where = "equipped", itemID = 1, count = 1 },
    }
    assert_eq(UI.SearchShownCount(UI.SearchSections(equippedResults)), 0,
        "a result the grid does not draw counts nothing")
    assert_eq(UI.SearchEmptyText("linen",
        UI.SearchShownCount(UI.SearchSections(equippedResults))),
        "No items match", "an undrawn-only answer still explains itself")
end

function tests.CloseForInCombatWaitsForCombatEnd(ns, assert_eq)
    local UI = ns.UI
    withWindow(ns, false, function()
        assert_eq(UI.OpenFor("mail", "Bags"), true, "the window opens for mail")
        local previous = _G.InCombatLockdown
        _G.InCombatLockdown = function() return true end
        assert_eq(UI.CloseFor("mail"), false, "combat blocks the close")
        assert_eq(UI.OpenedFor(), "mail", "the window stays open for mail")
        _G.InCombatLockdown = previous
        UI.OnCombatEnd()
        assert_eq(UI.OpenedFor(), nil, "combat end runs the pending close")
        UI.CloseFor("mail")
        UI.SelectView("Bags")
    end)
end

-- Footer layout tests: pure rectangles for the Bags view footer, with x
-- measured from the window's left edge and y from its bottom edge.

local function RectsOverlap(a, b)
    return a.left < b.right and b.left < a.right
        and a.bottom < b.top and b.bottom < a.top
end

function tests.FooterPiecesNeverOverlap(ns, assert_eq)
    local UI = ns.UI
    local width = UI.WindowWidth(UI.MaxColumns())
    local pieces = UI.FooterLayout(width)
    local names = { "money", "accountLabel", "accountMoney", "bagBar", "sort" }
    for i = 1, #names do
        local a = pieces[names[i]]
        assert_eq(type(a), "table", names[i] .. " is a rectangle")
        for _, field in ipairs({ "left", "right", "bottom", "top" }) do
            assert_eq(type(a[field]), "number", names[i] .. "." .. field .. " is a number")
        end
        assert_eq(a.left >= 0, true, names[i] .. " starts inside the window")
        assert_eq(a.right <= width, true, names[i] .. " ends inside the window")
        assert_eq(a.bottom >= 0, true, names[i] .. " starts inside the window")
        assert_eq(a.top <= 540, true, names[i] .. " ends inside the window") -- 540 is the window height
        for j = i + 1, #names do
            assert_eq(RectsOverlap(a, pieces[names[j]]), false,
                names[i] .. " does not overlap " .. names[j] .. " at width " .. width)
        end
    end
end

function tests.MoneyRowSitsBelowTheBagBarAndSortWithAGap(ns, assert_eq)
    local UI = ns.UI
    local width = UI.WindowWidth(UI.MaxColumns())
    local pieces = UI.FooterLayout(width)
    assert_eq(pieces.bagBar.bottom - pieces.money.top >= 14, true,
        "the bag bar sits at least 14 above the money row's top edge")
    assert_eq(pieces.sort.bottom - pieces.money.top >= 14, true,
        "the sort button sits at least 14 above the money row's top edge")
    assert_eq(pieces.bagBar.bottom - pieces.accountMoney.top >= 14, true,
        "the bag bar sits at least 14 above the account money's top edge")
    assert_eq(pieces.sort.bottom - pieces.accountLabel.top >= 14, true,
        "the sort button sits at least 14 above the account label's top edge")
    assert_eq(pieces.usage, nil, "there is no usage field any more")
end

function tests.SortSitsLeftOfTheBagBarAndAwayFromTheOtherPieces(ns, assert_eq)
    local UI = ns.UI
    local width = UI.WindowWidth(UI.MaxColumns())
    local layout = UI.FooterLayout(width)
    assert_eq(type(layout.sort), "table", "sort is a rectangle")
    for _, field in ipairs({ "left", "right", "bottom", "top" }) do
        assert_eq(type(layout.sort[field]), "number",
            "sort." .. field .. " is a number")
    end
    assert_eq(layout.sort.right + 8 <= layout.bagBar.left, true,
        "the sort button leaves a clear gap before the bag bar")
    for _, name in ipairs({ "bagBar", "money", "accountLabel", "accountMoney" }) do
        assert_eq(RectsOverlap(layout.sort, layout[name]), false,
            "sort does not overlap " .. name)
    end
    assert_eq(layout.sort.left >= 0, true, "sort starts inside the window")
    assert_eq(layout.sort.right <= width, true, "sort ends inside the window")
    assert_eq(layout.sort.top < 150, true,
        "sort sits in the footer, not up on the tabs/search row")
end

function tests.AccountTotalIsRightJustifiedToTheBagBar(ns, assert_eq)
    local UI = ns.UI
    local width = UI.WindowWidth(UI.MaxColumns())
    local layout = UI.FooterLayout(width)
    assert_eq(layout.accountMoney.right == layout.bagBar.right, true,
        "the account money is right-justified to the bag bar")
    assert_eq(layout.accountLabel.right == layout.accountMoney.left, true,
        "the account label ends where the account money starts")
    assert_eq(layout.money.left < layout.accountLabel.left, true,
        "the money stays to the left of the account label")
    assert_eq(layout.money.right <= layout.accountLabel.left, true,
        "the money does not run into the account label")
end

function tests.FooterLayoutIsStable(ns, assert_eq)
    local UI = ns.UI
    local first = UI.FooterLayout(UI.WindowWidth(UI.MaxColumns()))
    local second = UI.FooterLayout(UI.WindowWidth(UI.MaxColumns()))
    for _, name in ipairs({ "money", "accountLabel", "accountMoney", "bagBar" }) do
        for _, field in ipairs({ "left", "right", "bottom", "top" }) do
            assert_eq(first[name][field], second[name][field],
                name .. "." .. field .. " is the same on every call")
        end
    end
end

function tests.SortButtonIsLabelledAutoSortAndFitsIt(ns, assert_eq)
    local UI = ns.UI
    assert_eq(UI.SORT_LABEL, "Auto-Sort", "the sort button is labelled Auto-Sort")
    assert_eq(UI.SORT_BUTTON_WIDTH >= 80, true,
        "the button is wide enough for the Auto-Sort label")
    local layout = UI.FooterLayout(UI.WindowWidth(UI.MaxColumns()))
    assert_eq(layout.sort.right - layout.sort.left, UI.SORT_BUTTON_WIDTH,
        "the layout gives the sort button exactly its width")
end

function tests.FooterGapIsWiderAndTheBagBarStaysPut(ns, assert_eq)
    local UI = ns.UI
    local layout = UI.FooterLayout(UI.WindowWidth(UI.MaxColumns()))
    assert_eq(UI.FOOTER_ROW_GAP >= 14, true, "the footer row gap is at least 14")
    assert_eq(layout.bagBar.bottom, 70, "the bag bar stays 70 above the window bottom, matching the inset's 26 plus BAG_BAR_BOTTOM 44")
    assert_eq(layout.money.bottom >= 30, true, "the money row stays inside the inset")
end

function tests.FooterPiecesNeverOverlapAtEveryAllowedWidth(ns, assert_eq)
    local UI = ns.UI
    local names = { "money", "accountLabel", "accountMoney", "bagBar", "sort" }
    for n = UI.MinColumns(), UI.MaxWindowColumns() do
        local width = UI.WindowWidth(n)
        local pieces = UI.FooterLayout(width)
        for i = 1, #names do
            local a = pieces[names[i]]
            assert_eq(type(a), "table", names[i] .. " is a rectangle at width " .. width)
            for _, field in ipairs({ "left", "right", "bottom", "top" }) do
                assert_eq(type(a[field]), "number",
                    names[i] .. "." .. field .. " is a number at width " .. width)
            end
            assert_eq(a.left >= 0, true,
                names[i] .. ".left >= 0 at width " .. width)
            assert_eq(a.right <= width, true,
                names[i] .. ".right <= width at width " .. width)
            assert_eq(a.bottom >= 0, true,
                names[i] .. ".bottom >= 0 at width " .. width)
            assert_eq(a.top <= UI.MinHeight(), true,
                names[i] .. ".top <= MinHeight at width " .. width)
            for j = i + 1, #names do
                assert_eq(RectsOverlap(a, pieces[names[j]]), false,
                    names[i] .. " does not overlap " .. names[j] .. " at width " .. width)
            end
        end
    end
end

function tests.FooterKeepsItsOffsetsFromTheRightEdgeAtAnyWidth(ns, assert_eq)
    local UI = ns.UI
    local minWidth = UI.WindowWidth(UI.MinColumns())
    local minPieces = UI.FooterLayout(minWidth)
    local sortOffset = minWidth - minPieces.sort.right
    local bagBarOffset = minWidth - minPieces.bagBar.right
    local accountMoneyOffset = minWidth - minPieces.accountMoney.right
    local moneyLeft = minPieces.money.left
    local moneyBottom = minPieces.money.bottom
    for n = UI.MinColumns(), UI.MaxWindowColumns() do
        local width = UI.WindowWidth(n)
        local pieces = UI.FooterLayout(width)
        assert_eq(width - pieces.sort.right, sortOffset,
            "sort keeps its right-edge offset at width " .. width)
        assert_eq(width - pieces.bagBar.right, bagBarOffset,
            "bagBar keeps its right-edge offset at width " .. width)
        assert_eq(width - pieces.accountMoney.right, accountMoneyOffset,
            "accountMoney keeps its right-edge offset at width " .. width)
        assert_eq(pieces.money.left, moneyLeft,
            "money keeps its left-edge position at width " .. width)
        assert_eq(pieces.money.bottom, moneyBottom,
            "money keeps its bottom at width " .. width)
    end
end

function tests.FooterStaysAboveTheWindowBottomAtAnyHeight(ns, assert_eq)
    local UI = ns.UI
    -- FooterLayout takes only a width, so nothing in the footer measures
    -- from the top: heights 540 and 918 give the same pieces.
    local minPieces = UI.FooterLayout(UI.WindowWidth(UI.MinColumns()))
    local maxPieces = UI.FooterLayout(UI.WindowWidth(UI.MaxWindowColumns()))
    assert_eq(minPieces.bagBar.bottom, 70,
        "the bag bar sits at 70 above the bottom at the minimum width")
    assert_eq(maxPieces.bagBar.bottom, 70,
        "the bag bar sits at 70 above the bottom at the maximum width")
    assert_eq(minPieces.money.bottom, minPieces.accountMoney.bottom,
        "the money row and account money share a bottom at the minimum width")
    assert_eq(maxPieces.money.bottom, maxPieces.accountMoney.bottom,
        "the money row and account money share a bottom at the maximum width")
end

function tests.MinimumWindowIsWideEnoughForTheFooterRow(ns, assert_eq)
    local UI = ns.UI
    local pieces = UI.FooterLayout(UI.WindowWidth(UI.MinColumns()))
    assert_eq(pieces.money.right <= pieces.accountLabel.left, true,
        "the money row ends before the account label at the minimum width")
    assert_eq(pieces.sort.right + 8 <= pieces.bagBar.left, true,
        "the sort button keeps its gap before the bag bar at the minimum width")
end

return tests
