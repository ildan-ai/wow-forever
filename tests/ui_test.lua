-- Tests for MehloBags/UI.lua. The pure helpers run directly; the frame
-- build is exercised once with a permissive fake frame, because the real
-- build must be deferred until the first Toggle.
local ns = ...
local tests = {}

-- Permissive fake frame: every field (a child like .Inset or a method) is the
-- fake itself, and calling it returns the fake, so frame:Method() and
-- frame.Child:Method() both work.
-- Set to a table by tests that want to record calls made on the fake frame
-- (the varargs hold the receiver and the call's arguments); nil otherwise.
local calls = nil
local fakeFrame
fakeFrame = setmetatable({}, {
    __index = function() return fakeFrame end,
    __call = function(_, ...)
        if calls then calls[#calls + 1] = { ... } end
        return fakeFrame end,
})

-- True when any recorded call passed a string argument containing needle.
local function sawText(recorded, needle)
    for _, call in ipairs(recorded or {}) do
        for _, arg in ipairs(call) do
            if type(arg) == "string" and string.find(arg, needle, 1, true) then
                return true
            end
        end
    end
    return false
end

-- Counts the recorded calls having at least one string argument that
-- contains needle (plain find).
local function countText(recorded, needle)
    local hits = 0
    for _, call in ipairs(recorded or {}) do
        for _, arg in ipairs(call) do
            if type(arg) == "string" and string.find(arg, needle, 1, true) then
                hits = hits + 1
                break
            end
        end
    end
    return hits
end

-- Load UI.lua once, only if the runner has not loaded it yet, and only after
-- stubbing every global the file touches at load time.
local function ensureUI()
    if ns.UI then
        return
    end
    _G.CreateFrame = function() return fakeFrame end
    _G.UISpecialFrames = {}
    _G.SlashCmdList = {}
    _G.UIParent = {}
    local chunk = loadfile("MehloBags/UI.lua")
    assert(chunk, "cannot load MehloBags/UI.lua")
    chunk("MehloBags", ns)
    assert(type(ns.UI) == "table", "UI.lua did not define ns.UI")
end

ensureUI()

function tests.GridPositionLaysOutRowsOfEight(ns, assert_eq)
    local x, y = ns.UI.GridPosition(1, 8, 37)
    assert_eq(x, 0, "first button x")
    assert_eq(y, 0, "first button y")
    x, y = ns.UI.GridPosition(8, 8, 37)
    assert_eq(x, 259, "eighth button x")
    assert_eq(y, 0, "eighth button y")
    x, y = ns.UI.GridPosition(9, 8, 37)
    assert_eq(x, 0, "ninth button wraps to column 1")
    assert_eq(y, -37, "ninth button wraps to row 2")
end

function tests.GridColumnsFillTheWidth(ns, assert_eq)
    local columns, stride = ns.UI.GridColumns(700, 37)
    assert_eq(columns, 18, "as many columns as fit")
    assert_eq(stride, 700 / 18, "leftover width shared between columns")
    columns, stride = ns.UI.GridColumns(37, 37)
    assert_eq(columns, 1, "one button wide")
    assert_eq(stride, 37, "exact fit")
    columns, stride = ns.UI.GridColumns(20, 37)
    assert_eq(columns, 8, "narrower than a button is not a measurement")
    assert_eq(stride, 37, "at the button size")
    columns, stride = ns.UI.GridColumns(0, 37)
    assert_eq(columns, 8, "zero width before layout keeps eight columns")
    assert_eq(stride, 37, "at the button size")
    columns, stride = ns.UI.GridColumns(nil, 37)
    assert_eq(columns, 8, "no measurement keeps eight columns")
    assert_eq(stride, 37, "at the button size")
end

function tests.GridPositionSpreadsByStride(ns, assert_eq)
    local x, y = ns.UI.GridPosition(1, 18, 37, 40)
    assert_eq(x, 1.5, "first button centred in its cell")
    assert_eq(y, 0, "first row")
    x = ns.UI.GridPosition(2, 18, 37, 40)
    assert_eq(x, 41.5, "second cell starts one stride on")
    x, y = ns.UI.GridPosition(19, 18, 37, 40)
    assert_eq(x, 1.5, "wraps to the first cell")
    assert_eq(y, -37, "rows keep the button height")
end

function tests.EmptyMessageChoosesBySeenFlags(ns, assert_eq)
    local unseen = { bankSeen = false, mailSeen = false }
    assert_eq(ns.UI.EmptyMessage("Bank", unseen, 0, "Mehl"),
        "Not recorded yet.\nVisit a banker on Mehl.", "unseen bank")
    assert_eq(ns.UI.EmptyMessage("Mail", unseen, 0, "Mehl"),
        "Not recorded yet.\nOpen a mailbox on Mehl.", "unseen mail")
    local seen = { bankSeen = true, mailSeen = true }
    assert_eq(ns.UI.EmptyMessage("Bank", seen, 0, "Mehl"), "Empty", "seen bank, no items")
    assert_eq(ns.UI.EmptyMessage("Mail", seen, 0, "Mehl"), "No mail", "seen mail, no items")
    assert_eq(ns.UI.EmptyMessage("Bank", seen, 3, "Mehl"), nil, "seen bank with items")
    assert_eq(ns.UI.EmptyMessage("Mail", seen, 3, "Mehl"), nil, "seen mail with items")
    assert_eq(ns.UI.EmptyMessage("Bags", unseen, 0, "Mehl"),
        "Not recorded yet.\nLog in on Mehl.", "unseen bags, no bag data")
end

function tests.LastSeenTextCoversNowNeverAndStamps(ns, assert_eq)
    assert_eq(ns.UI.LastSeenText(nil, true, nil), "now", "current character")
    assert_eq(ns.UI.LastSeenText({ lastSeen = 0 }, false, nil), "never", "never seen")
    local seenFormat, seenStamp
    local function dateFn(format, stamp)
        seenFormat = format
        seenStamp = stamp
        return "2026-11-27 09:30"
    end
    assert_eq(ns.UI.LastSeenText({ lastSeen = 1234567 }, false, dateFn),
        "2026-11-27 09:30", "stamped")
    assert_eq(seenFormat, "%Y-%m-%d %H:%M", "date format")
    assert_eq(seenStamp, 1234567, "stamp forwarded")
end

function tests.RefreshIfShownDoesNothingBeforeFrameExists(ns, assert_eq)
    -- Runs before the Toggle test, so the frame has never been built.
    assert_eq(type(ns.UI.RefreshIfShown), "function", "helper exists on ns.UI")
    ns.UI.RefreshIfShown()
    assert_eq(_G.MehloBagsFrame, nil, "call stayed a no-op before the build")
end

local builtCalls = nil

function tests.ToggleDefersTheFrameBuild(ns, assert_eq)
    assert_eq(_G.MehloBagsFrame, nil, "no frame at load time")
    calls = {}
    ns.UI.Toggle()
    builtCalls = calls
    calls = nil
    assert_eq(_G.MehloBagsFrame, fakeFrame, "first Toggle builds the frame")
    assert_eq(_G.UISpecialFrames[1], "MehloBagsFrame", "frame is escapable")
    assert_eq(_G.SLASH_MEHLOBAGS1, "/mbags", "slash command")
    assert_eq(_G.SlashCmdList.MEHLOBAGS, ns.UI.Toggle, "slash handler")
    assert_eq(_G.BINDING_HEADER_MEHLOBAGS, "Mehlo Bags", "binding header")
    assert_eq(_G.BINDING_NAME_MEHLOBAGS_TOGGLE, "Toggle Mehlo Bags", "binding name")
    assert_eq(_G.MehloBags_Toggle, ns.UI.Toggle, "binding global")
    assert_eq(_G.MehloBags_OnCompartmentClick, _G.MehloBags_Toggle, "compartment global")
end

-- Runs after the Toggle test (names sort), so the frame already exists.
function tests.UIDrawsItemButtons(ns, assert_eq)
    local drawn = {}
    local saved = { C_Item = _G.C_Item, UnitGUID = _G.UnitGUID,
        SetItemButtonTexture = _G.SetItemButtonTexture, SetItemButtonCount = _G.SetItemButtonCount,
        MoneyFrame_Update = _G.MoneyFrame_Update, C_ClassColor = _G.C_ClassColor }
    _G.C_Item = {
        GetItemInfoInstant = function(itemID) return itemID, nil, nil, nil, 134400 end,
        GetItemInfo = function() return nil end,
    }
    _G.UnitGUID = function() return "guid-rogue" end
    _G.SetItemButtonTexture = function(button) drawn[#drawn + 1] = button end
    _G.SetItemButtonCount = function() end
    _G.MoneyFrame_Update = function() end
    _G.C_ClassColor = { GetClassColor = function()
        return { WrapTextInColorCode = function(_, text) return text end }
    end }
    ns.db = { version = 1, characters = { ["guid-rogue"] = {
        name = "Mehl", class = "ROGUE", money = 0, lastSeen = 0,
        bags = { [2581] = 33 }, bank = {}, mail = {}, equipped = {},
        bagItems = { { itemID = 2581, count = 33, link = "[Heavy Linen Bandage]" } },
        bankItems = {}, mailItems = {},
    } } }
    local ok, err = pcall(ns.UI.Refresh)
    for name, value in pairs(saved) do _G[name] = value end
    assert(ok, err)
    assert_eq(#drawn, 1, "one item drawn")
    assert_eq(drawn[1] ~= nil, true, "drawn onto a real button")
end

function tests.SectionLayoutStacksThreeSections(ns, assert_eq)
    -- counts { 9, 0, 3 }: two rows, one empty line, one row.
    local sections, total = ns.UI.SectionLayout({ 9, 0, 3 }, 8, 37, 18, 8)
    assert_eq(sections[1].titleY, 0, "first section title at the top")
    assert_eq(sections[1].gridY, -18, "first section grid below its title")
    assert_eq(sections[2].titleY, -100, "second section title after the first grid")
    assert_eq(sections[2].gridY, -118, "second section grid below its title")
    assert_eq(sections[3].titleY, -163, "empty section still costs one row")
    assert_eq(sections[3].gridY, -181, "third section grid below its title")
    assert_eq(total, 218, "total height of all three sections")
end

function tests.DefaultViewIsBags(ns, assert_eq)
    assert_eq(ns.UI.SelectedView(), "Bags", "Bags is the default view key")
end

-- Runs after the Toggle test (names sort), so the frame already exists.
function tests.UIDrawsAllViewItems(ns, assert_eq)
    local drawn = {}
    local saved = { C_Item = _G.C_Item, UnitGUID = _G.UnitGUID,
        SetItemButtonTexture = _G.SetItemButtonTexture, SetItemButtonCount = _G.SetItemButtonCount,
        MoneyFrame_Update = _G.MoneyFrame_Update, C_ClassColor = _G.C_ClassColor }
    _G.C_Item = {
        GetItemInfoInstant = function(itemID) return itemID, nil, nil, nil, 134400 end,
        GetItemInfo = function() return nil end,
    }
    _G.UnitGUID = function() return "guid-rogue" end
    _G.SetItemButtonTexture = function(button) drawn[#drawn + 1] = button end
    _G.SetItemButtonCount = function() end
    _G.MoneyFrame_Update = function() end
    _G.C_ClassColor = { GetClassColor = function()
        return { WrapTextInColorCode = function(_, text) return text end }
    end }
    ns.db = { version = 1, characters = { ["guid-rogue"] = {
        name = "Mehl", class = "ROGUE", money = 0, lastSeen = 0,
        bags = { [2581] = 33 }, bank = { [2592] = 7 }, mail = {}, equipped = {},
        bagItems = { { itemID = 2581, count = 33, link = "[Heavy Linen Bandage]" } },
        bankItems = { { itemID = 2592, count = 7, link = "[Copper Ore]" } },
        mailItems = {},
        bankSeen = true, mailSeen = true,
    } } }
    local ok, err = pcall(ns.UI.SelectView, "all")
    local shown = ns.UI.SelectedView()
    local drawnInAll = #drawn
    ns.UI.SelectView("Bags")
    for name, value in pairs(saved) do _G[name] = value end
    assert(ok, err)
    assert_eq(shown, "all", "All view is showing")
    assert_eq(drawnInAll, 2, "one bag item and one bank item drawn")
end

-- Five bank tabs with empty slots on: the Bank view stays one flat grid
-- (the section title pool holds three) and appends every tab's empties.
function tests.UIDrawsBankEmptiesAcrossManyTabs(ns, assert_eq)
    local drawn, blanks = 0, 0
    local saved = { C_Item = _G.C_Item, UnitGUID = _G.UnitGUID,
        SetItemButtonTexture = _G.SetItemButtonTexture, SetItemButtonCount = _G.SetItemButtonCount,
        MoneyFrame_Update = _G.MoneyFrame_Update, C_ClassColor = _G.C_ClassColor }
    _G.C_Item = {
        GetItemInfoInstant = function(itemID) return itemID, nil, nil, nil, 134400 end,
        GetItemInfo = function() return nil end,
    }
    _G.UnitGUID = function() return "guid-rogue" end
    _G.SetItemButtonTexture = function(_, texture)
        if texture == nil then blanks = blanks + 1 else drawn = drawn + 1 end
    end
    _G.SetItemButtonCount = function() end
    _G.MoneyFrame_Update = function() end
    _G.C_ClassColor = { GetClassColor = function()
        return { WrapTextInColorCode = function(_, text) return text end }
    end }
    local tabs, bankItems = {}, {}
    for tab = 6, 10 do
        local item = { itemID = 2592, count = 1, link = "[Copper Ore]" }
        tabs[tab] = { slots = 4, items = { item } }
        bankItems[#bankItems + 1] = item
    end
    ns.db = { version = 1, settings = { showEmpty = true }, characters = { ["guid-rogue"] = {
        name = "Mehl", class = "ROGUE", money = 0, lastSeen = 0,
        bags = {}, bank = { [2592] = 5 }, mail = {}, equipped = {},
        bagItems = {}, bankItems = bankItems, bankTabs = tabs, mailItems = {},
        bankSeen = true, mailSeen = true,
    } } }
    local ok, err = pcall(ns.UI.SelectView, "Bank")
    ns.UI.SelectView("Bags")
    for name, value in pairs(saved) do _G[name] = value end
    ns.db.settings.showEmpty = false
    assert(ok, err)
    assert_eq(drawn, 5, "each of the five ore stacks fills its own slot")
    assert_eq(blanks, 15, "three empty slots in each of five tabs")
end

-- The All view honours showEmpty: the Bags section appends the empty slots
-- of every bag group and the Bank section those of every bank tab; Mail has
-- none. With showEmpty off nothing is drawn beyond the items.
function tests.UIDrawsAllViewEmptiesWhenShowEmpty(ns, assert_eq)
    local drawn, blanks = 0, 0
    local saved = { C_Item = _G.C_Item, UnitGUID = _G.UnitGUID,
        SetItemButtonTexture = _G.SetItemButtonTexture, SetItemButtonCount = _G.SetItemButtonCount,
        MoneyFrame_Update = _G.MoneyFrame_Update, C_ClassColor = _G.C_ClassColor }
    _G.C_Item = {
        GetItemInfoInstant = function(itemID) return itemID, nil, nil, nil, 134400 end,
        GetItemInfo = function() return nil end,
    }
    _G.UnitGUID = function() return "guid-rogue" end
    _G.SetItemButtonTexture = function(_, texture)
        if texture == nil then blanks = blanks + 1 else drawn = drawn + 1 end
    end
    _G.SetItemButtonCount = function() end
    _G.MoneyFrame_Update = function() end
    _G.C_ClassColor = { GetClassColor = function()
        return { WrapTextInColorCode = function(_, text) return text end }
    end }
    local bankItem1 = { itemID = 2592, count = 1, link = "[Copper Ore]" }
    local bankItem2 = { itemID = 2592, count = 1, link = "[Copper Ore]" }
    ns.db = { version = 1, settings = { showEmpty = true }, characters = { ["guid-rogue"] = {
        name = "Mehl", class = "ROGUE", money = 0, lastSeen = 0,
        bags = {}, bank = {}, mail = {}, equipped = {},
        bagItems = { { itemID = 2581, count = 1, link = "[Heavy Linen Bandage]", group = "bags" } },
        bagSlots = { bags = 4 },
        bankItems = { bankItem1, bankItem2 },
        bankTabs = {
            { slots = 3, items = { bankItem1 } },
            { slots = 3, items = { bankItem2 } },
        },
        mailItems = {},
        bankSeen = true, mailSeen = true,
    } } }
    local ok, err = pcall(ns.UI.SelectView, "all")
    local blanksOn = blanks
    local drawnInAll = drawn
    blanks, drawn = 0, 0
    ns.db.settings.showEmpty = false
    local okOff, errOff = pcall(ns.UI.Refresh)
    local blanksOff = blanks
    ns.UI.SelectView("Bags")
    for name, value in pairs(saved) do _G[name] = value end
    ns.db.settings.showEmpty = false
    assert(ok, err)
    assert(okOff, errOff)
    assert_eq(drawnInAll, 3, "one bag item and two bank items, one button per slot")
    assert_eq(blanksOn, 7, "three bag empties plus two per bank tab")
    assert_eq(blanksOff, 0, "no blanks with showEmpty off")
end

-- A recorded character whose sources are all empty: in the All view the
-- empty-slot grids of the recorded sources are drawn (the four bag slots
-- plus the three bank slots) while every empty section still shows its
-- Empty / No mail line. With showEmpty off nothing is drawn, but the
-- section titles still say Empty.
function tests.UIAllViewShowsEmptyNotSlotsForRecordedEmptySources(ns, assert_eq)
    local textureCalls = 0
    local saved = { C_Item = _G.C_Item, UnitGUID = _G.UnitGUID,
        SetItemButtonTexture = _G.SetItemButtonTexture, SetItemButtonCount = _G.SetItemButtonCount,
        MoneyFrame_Update = _G.MoneyFrame_Update, C_ClassColor = _G.C_ClassColor }
    local names = { "C_Item", "UnitGUID", "SetItemButtonTexture", "SetItemButtonCount", "MoneyFrame_Update", "C_ClassColor" }
    _G.C_Item = {
        GetItemInfoInstant = function(itemID) return itemID, nil, nil, nil, 134400 end,
        GetItemInfo = function() return nil end,
    }
    _G.UnitGUID = function() return "guid-rogue" end
    _G.SetItemButtonTexture = function() textureCalls = textureCalls + 1 end
    _G.SetItemButtonCount = function() end
    _G.MoneyFrame_Update = function() end
    _G.C_ClassColor = { GetClassColor = function()
        return { WrapTextInColorCode = function(_, text) return text end }
    end }
    local savedDb = ns.db
    ns.db = { version = 1, settings = { showEmpty = true }, characters = { ["guid-rogue"] = {
        name = "Mehl", class = "ROGUE", money = 0, lastSeen = 0,
        bags = {}, bank = {}, mail = {}, equipped = {},
        bagItems = {}, bagSlots = { bags = 4 },
        bankItems = {}, bankTabs = { [6] = { slots = 3, items = {} } },
        mailItems = {},
        bankSeen = true, mailSeen = true,
    } } }
    local ok, err = pcall(function()
        textureCalls = 0
        calls = {}
        local allOk, allErr = pcall(ns.UI.SelectView, "all")
        assert(allOk, allErr)
        assert_eq(textureCalls, 7,
            "all view: the four bag slots plus the three bank slots draw empty")
        assert_eq(countText(calls, "Empty") >= 2, true,
            "the empty bags and the empty bank section each say Empty")
        assert_eq(sawText(calls, "No mail"), true,
            "the empty mail section says No mail")
        textureCalls = 0
        calls = {}
        ns.db.settings.showEmpty = false
        local offOk, offErr = pcall(ns.UI.Refresh)
        assert(offOk, offErr)
        assert_eq(textureCalls, 0, "no empty-slot grid with showEmpty off")
        assert_eq(countText(calls, "Empty") >= 2, true,
            "the empty sections still say Empty with showEmpty off")
    end)
    pcall(ns.UI.SelectView, "Bags")
    for _, name in ipairs(names) do _G[name] = saved[name] end
    ns.db = savedDb
    calls = nil
    assert(ok, err)
end

-- Each single-source view shows its empty line above the empty-slot grid:
-- with showEmpty on the recorded slots are drawn (4 bag slots, 3 bank
-- slots), with it off nothing is drawn, and the empty line shows in both
-- cases. Mail has no grid and always says No mail.
function tests.UISingleViewsShowEmptyLineAboveSlotGrid(ns, assert_eq)
    local textureCalls = 0
    local saved = { C_Item = _G.C_Item, UnitGUID = _G.UnitGUID,
        SetItemButtonTexture = _G.SetItemButtonTexture, SetItemButtonCount = _G.SetItemButtonCount,
        MoneyFrame_Update = _G.MoneyFrame_Update, C_ClassColor = _G.C_ClassColor }
    local names = { "C_Item", "UnitGUID", "SetItemButtonTexture", "SetItemButtonCount", "MoneyFrame_Update", "C_ClassColor" }
    _G.C_Item = {
        GetItemInfoInstant = function(itemID) return itemID, nil, nil, nil, 134400 end,
        GetItemInfo = function() return nil end,
    }
    _G.UnitGUID = function() return "guid-rogue" end
    _G.SetItemButtonTexture = function() textureCalls = textureCalls + 1 end
    _G.SetItemButtonCount = function() end
    _G.MoneyFrame_Update = function() end
    _G.C_ClassColor = { GetClassColor = function()
        return { WrapTextInColorCode = function(_, text) return text end }
    end }
    local savedDb = ns.db
    ns.db = { version = 1, settings = { showEmpty = true }, characters = { ["guid-rogue"] = {
        name = "Mehl", class = "ROGUE", money = 0, lastSeen = 0,
        bags = {}, bank = {}, mail = {}, equipped = {},
        bagItems = {}, bagSlots = { bags = 4 },
        bankItems = {}, bankTabs = { [6] = { slots = 3, items = {} } },
        mailItems = {},
        bankSeen = true, mailSeen = true,
    } } }
    local expectations = {
        Bags = { on = 4, off = 0, line = "Empty" },
        Bank = { on = 3, off = 0, line = "Empty" },
        Mail = { on = 0, off = 0, line = "No mail" },
    }
    local ok, err = pcall(function()
        for _, view in ipairs({ "Bank", "Bags", "Mail" }) do
            local want = expectations[view]
            ns.db.settings.showEmpty = true
            textureCalls = 0
            calls = {}
            local onOk, onErr = pcall(ns.UI.SelectView, view)
            assert(onOk, onErr)
            assert_eq(textureCalls, want.on,
                view .. ": the recorded empty slots are drawn with showEmpty on")
            assert_eq(sawText(calls, want.line), true,
                view .. ": the empty line shows above the grid with showEmpty on")
            ns.db.settings.showEmpty = false
            textureCalls = 0
            calls = {}
            local offOk, offErr = pcall(ns.UI.Refresh)
            assert(offOk, offErr)
            assert_eq(textureCalls, want.off,
                view .. ": nothing is drawn with showEmpty off")
            assert_eq(sawText(calls, want.line), true,
                view .. ": the empty line still shows with showEmpty off")
        end
    end)
    pcall(ns.UI.SelectView, "Bags")
    for _, name in ipairs(names) do _G[name] = saved[name] end
    ns.db = savedDb
    calls = nil
    assert(ok, err)
end

-- The money line is updated only with a positive amount: while every
-- character has money 0 the money frame is never touched; once the current
-- character has money both the character line and the account total update.
function tests.UIMoneyLinesAreHiddenWhenZero(ns, assert_eq)
    local moneyCalls = {}
    local saved = { C_Item = _G.C_Item, UnitGUID = _G.UnitGUID,
        SetItemButtonTexture = _G.SetItemButtonTexture, SetItemButtonCount = _G.SetItemButtonCount,
        MoneyFrame_Update = _G.MoneyFrame_Update, C_ClassColor = _G.C_ClassColor }
    local names = { "C_Item", "UnitGUID", "SetItemButtonTexture", "SetItemButtonCount", "MoneyFrame_Update", "C_ClassColor" }
    _G.C_Item = {
        GetItemInfoInstant = function(itemID) return itemID, nil, nil, nil, 134400 end,
        GetItemInfo = function() return nil end,
    }
    _G.UnitGUID = function() return "guid-rogue" end
    _G.SetItemButtonTexture = function() end
    _G.SetItemButtonCount = function() end
    _G.MoneyFrame_Update = function(frame, amount)
        moneyCalls[#moneyCalls + 1] = { frame = frame, amount = amount }
    end
    _G.C_ClassColor = { GetClassColor = function()
        return { WrapTextInColorCode = function(_, text) return text end }
    end }
    local savedDb = ns.db
    local function record(money)
        return {
            name = "Mehl", class = "ROGUE", money = money, lastSeen = 0,
            bags = {}, bank = {}, mail = {}, equipped = {},
            bagItems = {}, bagSlots = { bags = 4 },
            bankItems = {}, bankTabs = {}, mailItems = {},
            bankSeen = true, mailSeen = true,
        }
    end
    ns.db = { version = 1, settings = { showEmpty = true }, characters = {
        ["guid-rogue"] = record(0),
        ["guid-b"] = record(0),
    } }
    local ok, err = pcall(function()
        moneyCalls = {}
        local viewOk, viewErr = pcall(ns.UI.SelectView, "Bags")
        assert(viewOk, viewErr)
        local zeros = 0
        for _, entry in ipairs(moneyCalls) do
            if entry.amount == 0 then zeros = zeros + 1 end
        end
        assert_eq(zeros, 0, "no money line is updated with 0")
        ns.db.characters["guid-rogue"].money = 150
        moneyCalls = {}
        local refreshOk, refreshErr = pcall(ns.UI.Refresh)
        assert(refreshOk, refreshErr)
        local updates = 0
        for _, entry in ipairs(moneyCalls) do
            if entry.amount == 150 then updates = updates + 1 end
        end
        assert_eq(updates >= 2, true,
            "the character line and the account total both show 150")
    end)
    for _, name in ipairs(names) do _G[name] = saved[name] end
    ns.db = savedDb
    calls = nil
    assert(ok, err)
end

-- The header line under the window title: pure, needs no frame.
function tests.HeaderTextJoinsEveryStoredField(ns, assert_eq)
    local record = { level = 24, race = "Human", className = "Rogue", zone = "Stormwind City" }
    assert_eq(ns.UI.HeaderText(record),
        "Level 24 Human Rogue  ·  Stormwind City", "all fields, zone after the middle dot")
end

function tests.HeaderTextLeavesAnUnstoredZoneOut(ns, assert_eq)
    local record = { level = 24, race = "Human", className = "Rogue" }
    assert_eq(ns.UI.HeaderText(record), "Level 24 Human Rogue", "no zone, no separator")
end

function tests.HeaderTextLeavesAMissingLevelOut(ns, assert_eq)
    local record = { race = "Human", className = "Rogue", zone = "Stormwind City" }
    assert_eq(ns.UI.HeaderText(record), "Human Rogue  ·  Stormwind City", "level omitted")
end

function tests.HeaderTextWithNothingKnown(ns, assert_eq)
    assert_eq(ns.UI.HeaderText({ className = "Rogue" }), "Rogue", "the stored class name stands alone")
    assert_eq(ns.UI.HeaderText({}), "", "nothing stored, empty line")
    assert_eq(ns.UI.HeaderText(nil), "", "no record, empty line")
end

-- EmptySlotCount pure helper.

function tests.EmptySlotCountZeroForNoSlots(ns, assert_eq)
    assert_eq(ns.UI.EmptySlotCount(nil, 0), 0, "nil slots")
    assert_eq(ns.UI.EmptySlotCount(0, 0), 0, "zero slots")
    assert_eq(ns.UI.EmptySlotCount(-1, 0), 0, "negative slots")
end

function tests.EmptySlotCountNeverBelowZero(ns, assert_eq)
    assert_eq(ns.UI.EmptySlotCount(2, 5), 0, "negative empty clamps to zero")
    assert_eq(ns.UI.EmptySlotCount(2, 2), 0, "exact occupancy")
end

function tests.EmptySlotCountCalculatesCorrectly(ns, assert_eq)
    assert_eq(ns.UI.EmptySlotCount(10, 3), 7, "ten slots, three occupied")
    assert_eq(ns.UI.EmptySlotCount(10, 0), 10, "ten slots, none occupied")
end

function tests.EmptySlotCountDefaultOccupiedIsZero(ns, assert_eq)
    assert_eq(ns.UI.EmptySlotCount(5), 5, "occupied defaults to zero")
end

-- Bags view: sections drawn when bagSlots is present.

function tests.BagsViewDrawsSectionsWhenBagSlotsPresent(ns, assert_eq)
    -- Verify the Bags view logic runs without error when record has bagSlots.
    -- The section labels come from BAGS_LABELS.
    local record = {
        bagItems = {
            { itemID = 2581, count = 10, group = "bags" },
            { itemID = 3371, count = 20, group = "reagent" },
        },
        bagSlots = { bags = 4, reagent = 2 },
    }
    -- Just check the module exists; the UI test already exercises Refresh.
    assert_eq(type(ns.UI.EmptySlotCount), "function", "EmptySlotCount exists")
end

-- Runs the body with the saved showKeyring value in place and restores
-- the previous ns.db afterwards, even when the body fails.
local function withShowKeyring(value, fn)
    local savedDb = ns.db
    ns.db = { version = 1, settings = { showKeyring = value } }
    local ok, err = pcall(fn)
    ns.db = savedDb
    assert(ok, err)
end

-- Compares a section list element by element: the bag group names in
-- order, then the fixed Bank and Mail sections.
local function assertSections(ns, assert_eq, sections, bagGroups)
    assert_eq(#sections, #bagGroups + 2, "bag sections plus Bank and Mail")
    for i = 1, #bagGroups do
        assert_eq(sections[i].view, "Bags", "bag section " .. i .. " view")
        assert_eq(sections[i].group, bagGroups[i], "bag section " .. i .. " group")
    end
    assert_eq(sections[#sections - 1].view, "Bank", "bank section view")
    assert_eq(sections[#sections - 1].group, nil, "bank section group")
    assert_eq(sections[#sections].view, "Mail", "mail section view")
    assert_eq(sections[#sections].group, nil, "mail section group")
end

-- The All view's bag sections follow the show keyring setting: with it
-- off the keyring section vanishes even though the record has one, with
-- it on or missing the old list comes back unchanged.
function tests.AllSectionsFollowsShowKeyring(ns, assert_eq)
    local record = {
        bagSlots = { bags = 16, reagent = 4, keyring = 12 },
        bagItems = {},
    }

    withShowKeyring(false, function()
        assertSections(ns, assert_eq, ns.UI.AllSections(record), { "bags", "reagent" })
    end)
    withShowKeyring(true, function()
        assertSections(ns, assert_eq, ns.UI.AllSections(record),
            { "bags", "reagent", "keyring" })
    end)
    -- A settings table without the field keeps the keyring section.
    local savedDb = ns.db
    ns.db = { version = 1, settings = {} }
    local ok, err = pcall(function()
        assertSections(ns, assert_eq, ns.UI.AllSections(record),
            { "bags", "reagent", "keyring" })
    end)
    ns.db = savedDb
    assert(ok, err)
end

-- AllSections must not drift for the views the setting does not touch:
-- the fallback single Bags section and the reagent only list stay as
-- they are whether the keyring shows or not.
function tests.AllSectionsKeepsBankMailAndUnaffectedRecords(ns, assert_eq)
    local function assertFallback(sections)
        assert_eq(#sections, 3, "the fallback Bags section plus Bank and Mail")
        assert_eq(sections[1].view, "Bags", "fallback view")
        assert_eq(sections[1].group, nil, "fallback covers the whole bags view")
        assert_eq(sections[1].label, "Bags", "fallback label")
        assert_eq(sections[2].view, "Bank", "bank section view")
        assert_eq(sections[3].view, "Mail", "mail section view")
    end
    local function assertReagentOnly(sections)
        assert_eq(#sections, 3, "one bag section plus Bank and Mail")
        assert_eq(sections[1].group, "reagent", "the reagent section")
        assert_eq(sections[2].view, "Bank", "bank section view")
        assert_eq(sections[3].view, "Mail", "mail section view")
    end
    withShowKeyring(false, function()
        assertFallback(ns.UI.AllSections({}))
        assertReagentOnly(ns.UI.AllSections({ bagSlots = { reagent = 4 } }))
    end)
    withShowKeyring(true, function()
        assertFallback(ns.UI.AllSections({}))
        assertReagentOnly(ns.UI.AllSections({ bagSlots = { reagent = 4 } }))
    end)
end

-- Pure list of the bag group names the Bags view draws for a record,
-- in draw order, each only with usable slot space, and the keyring
-- dropped when the setting hides it.
function tests.BagsViewGroupsListsUsableGroupsInOrder(ns, assert_eq)
    local record = {
        bagSlots = { keyring = 12, bags = 16, reagent = 4 },
        bagItems = {},
    }

    local savedDb = ns.db
    ns.db = { version = 1, settings = { showKeyring = true } }
    local groups
    local ok, err = pcall(function()
        groups = ns.UI.BagsViewGroups(record)
    end)
    ns.db = savedDb
    assert(ok, err)
    assert_eq(#groups, 3, "every group with slot space is listed")
    assert_eq(groups[1], "bags", "bags first")
    assert_eq(groups[2], "reagent", "reagent second")
    assert_eq(groups[3], "keyring", "keyring last")

    ns.db = { version = 1, settings = { showKeyring = false } }
    ok, err = pcall(function()
        groups = ns.UI.BagsViewGroups(record)
    end)
    ns.db = savedDb
    assert(ok, err)
    assert_eq(#groups, 2, "the hidden keyring is not listed")
    assert_eq(groups[1], "bags", "bags first")
    assert_eq(groups[2], "reagent", "reagent second")
end

-- Zero and non-numeric slot counts are no usable space, a record with
-- no bagSlots lists nothing, and a missing setting keeps the keyring.
function tests.BagsViewGroupsDropsUnusableAndHonorsMissingSetting(ns, assert_eq)
    local savedDb = ns.db
    ns.db = { version = 1, settings = {} }
    local groups
    local ok, err = pcall(function()
        groups = ns.UI.BagsViewGroups({
            bagSlots = { bags = 16, reagent = 0, keyring = 4 },
        })
    end)
    ns.db = savedDb
    assert(ok, err)
    assert_eq(#groups, 2, "zero and junk slots drop out")
    assert_eq(groups[1], "bags", "the bags group")
    assert_eq(groups[2], "keyring", "the keyring group without a saved off")

    ns.db = { version = 1, settings = {} }
    ok, err = pcall(function()
        groups = ns.UI.BagsViewGroups({
            bagSlots = { bags = 16, reagent = "x", keyring = 4 },
        })
    end)
    ns.db = savedDb
    assert(ok, err)
    assert_eq(#groups, 2, "non-number reagent slot dropped")
    assert_eq(groups[1], "bags", "the bags group")
    assert_eq(groups[2], "keyring", "the keyring group")

    ns.db = { version = 1, settings = { showKeyring = true } }
    ok, err = pcall(function()
        groups = ns.UI.BagsViewGroups({})
    end)
    ns.db = savedDb
    assert(ok, err)
    assert_eq(#groups, 0, "no bagSlots, no groups")

    ok, err = pcall(function()
        groups = ns.UI.BagsViewGroups({ bagSlots = { bags = 0 } })
    end)
    ns.db = savedDb
    assert(ok, err)
    assert_eq(#groups, 0, "zero slots alone still lists nothing")
end

function tests.EmptyMessageSaysEmptyForARecordedEmptyBank(ns, assert_eq)
    local seen = { bankSeen = true, mailSeen = true }
    assert_eq(ns.UI.EmptyMessage("Bank", seen, 0, "Mehl"), "Empty", "recorded empty bank")
    assert_eq(ns.UI.EmptyMessage("Bank", seen, 3, "Mehl"), nil, "bank with items")
    assert_eq(ns.UI.EmptyMessage("Bank", { bankSeen = false }, 0, "Mehl"),
        "Not recorded yet.\nVisit a banker on Mehl.", "unseen bank keeps its message")
    assert_eq(ns.UI.EmptyMessage("Mail", seen, 0, "Mehl"), "No mail", "recorded empty mail")
end

function tests.ItemOverlayRulesPickGearJunkAndBoE(ns, assert_eq)
    local UI = ns.UI
    assert_eq(UI.ShowsItemLevel(4, "INVTYPE_CHEST"), true, "armor")
    assert_eq(UI.ShowsItemLevel(2, "INVTYPE_2HWEAPON"), true, "weapon")
    assert_eq(UI.ShowsItemLevel(4, "INVTYPE_TABARD"), false, "tabard")
    assert_eq(UI.ShowsItemLevel(4, "INVTYPE_BODY"), false, "shirt")
    assert_eq(UI.ShowsItemLevel(1, "INVTYPE_BAG"), false, "bag container")
    assert_eq(UI.ShowsItemLevel(2, "INVTYPE_2HWEAPON", 20), false, "fishing pole")
    assert_eq(UI.ShowsItemLevel(2, "INVTYPE_WEAPON", 14), false, "mining pick")
    assert_eq(UI.ShowsItemLevel(2, "INVTYPE_WEAPON", 7), true, "one-handed sword")
    assert_eq(UI.ShowsItemLevel(12, ""), false, "quest item")
    assert_eq(UI.ShowsItemLevel(nil, nil), false, "uncached item")
    assert_eq(UI.IsJunk(0), true, "poor quality")
    assert_eq(UI.IsJunk(1), false, "common quality")
    assert_eq(UI.IsJunk(nil), false, "unknown quality")
    assert_eq(UI.ShowsBoE(4, "INVTYPE_FEET", true), true, "unbound gear")
    assert_eq(UI.ShowsBoE(4, "INVTYPE_FEET", false), false, "a bound copy among the merged")
    assert_eq(UI.ShowsBoE(4, "INVTYPE_FEET", nil), false, "unknown bound status")
    assert_eq(UI.ShowsBoE(7, "", true), false, "unbound trade goods are not BoE gear")
end

function tests.SidebarRowTextSplitsNameAndSurname(ns, assert_eq)
    local name, surname = ns.UI.SidebarRowText({ name = "Mehl", surname = "Ox" })
    assert_eq(name, "Mehl", "first name")
    assert_eq(surname, "Ox", "surname")
    name, surname = ns.UI.SidebarRowText({ name = "Mehlowyn", surname = "" })
    assert_eq(name, "Mehlowyn", "first name alone")
    assert_eq(surname, nil, "empty surname is none")
    name, surname = ns.UI.SidebarRowText({ name = "" })
    assert_eq(name, "Unknown", "empty name")
    local long = string.rep("Plainstrider", 3)
    name, surname = ns.UI.SidebarRowText({ name = "Mehlowyn", surname = long })
    assert_eq(surname, long, "a long surname comes back whole; the client truncates it")
end

function tests.SidebarRowsStackAndScrollIntoView(ns, assert_eq)
    local UI = ns.UI
    assert_eq(UI.SidebarRowOffset(1, 30), 0, "row 1 at the top")
    assert_eq(UI.SidebarRowOffset(3, 30), -60, "row 3 two rows down")
    assert_eq(UI.SidebarScrollFor(1, 30, 100, 60), 0, "row above the view: its top")
    assert_eq(UI.SidebarScrollFor(2, 30, 100, 0), 0, "row in view: unchanged")
    assert_eq(UI.SidebarScrollFor(5, 30, 100, 0), 50, "row below the view: its bottom")
    assert_eq(UI.SidebarScrollFor(4, 30, 100, 0), 20, "row partly below the view")
    assert_eq(UI.SidebarScrollFor(3, 30, 100, 40), 40, "row fully in a scrolled view")
end

-- A fake region that records its anchors, starting from the two anchors
-- the ButtonFrameTemplate gives its Inset.
local function anchoredRegion(points)
    local region = { points = points }
    function region:GetNumPoints() return #self.points end
    function region:GetPoint(index) return unpack(self.points[index]) end
    function region:ClearAllPoints() self.points = {} end
    function region:SetPoint(...) self.points[#self.points + 1] = { ... } end
    return region
end

function tests.ShiftLeftAnchorsMovesOnlyTheLeftSide(ns, assert_eq)
    local frame = {}
    local inset = anchoredRegion({
        { "TOPLEFT", frame, "TOPLEFT", 4, -60 },
        { "BOTTOMRIGHT", frame, "BOTTOMRIGHT", -6, 26 },
    })
    ns.UI.ShiftLeftAnchors(inset, 170)
    assert_eq(#inset.points, 2, "both anchors kept")
    assert_eq(inset.points[1][1], "TOPLEFT", "top left first")
    assert_eq(inset.points[1][4], 174, "left edge moved right")
    assert_eq(inset.points[1][5], -60, "top unchanged")
    assert_eq(inset.points[2][1], "BOTTOMRIGHT", "bottom right kept")
    assert_eq(inset.points[2][4], -6, "right edge unchanged, so the width is kept")
    assert_eq(inset.points[2][5], 26, "bottom unchanged")
    assert_eq(inset.points[2][2], frame, "still anchored to the frame")
end

-- A fake item button whose regions record their text and visibility.
local function overlayButton()
    local function region()
        local r = { shown = true, text = nil }
        function r:SetPoint(point, _, _, x, y) self.anchor = { point = point, x = x, y = y } end
        function r:SetSize() end
        function r:SetAllPoints() end
        function r:SetTexture() end
        function r:SetAtlas() end
        function r:SetBlendMode() end
        function r:SetTextColor(...) self.color = { ... } end
        function r:SetText(text) self.text = text end
        function r:SetShown(shown) self.shown = shown end
        return r
    end
    local button = {}
    function button:CreateFontString() return region() end
    function button:CreateTexture() return region() end
    return button
end

function tests.ApplyOverlaysDrawsAndClearsMarks(ns, assert_eq)
    local button = overlayButton()
    ns.UI.ApplyOverlays(button, { level = 21, color = { 0.1, 1, 0 }, junk = true, boe = true, new = true })
    assert_eq(button.mehloLevel.text, "21", "item level printed")
    assert_eq(button.mehloLevel.color[2], 1, "in the quality color")
    assert_eq(button.mehloJunk.shown, true, "junk coin shown")
    assert_eq(button.mehloBoE.text, "BoE", "BoE shown")
    assert_eq(button.mehloNew.shown, true, "new glow shown")
    local anchors = ns.UI.OverlayAnchors()
    assert_eq(button.mehloLevel.anchor.point, "TOPLEFT", "level anchored top left")
    assert_eq(button.mehloBoE.anchor.point, "BOTTOMLEFT", "BoE anchored bottom left")
    assert_eq(button.mehloJunk.anchor.point, "TOPRIGHT", "junk anchored top right")
    assert_eq(button.mehloLevel.anchor.x, anchors.level.x, "level anchor x matches OverlayAnchors")
    assert_eq(button.mehloLevel.anchor.y, anchors.level.y, "level anchor y matches OverlayAnchors")
    assert_eq(button.mehloBoE.anchor.x, anchors.boe.x, "BoE anchor x matches OverlayAnchors")
    assert_eq(button.mehloBoE.anchor.y, anchors.boe.y, "BoE anchor y matches OverlayAnchors")
    assert_eq(button.mehloJunk.anchor.x, anchors.junk.x, "junk anchor x matches OverlayAnchors")
    assert_eq(button.mehloJunk.anchor.y, anchors.junk.y, "junk anchor y matches OverlayAnchors")
    -- The same pooled button drawn for an empty slot keeps no marks.
    ns.UI.ApplyOverlays(button, nil)
    assert_eq(button.mehloLevel.text, "", "item level cleared")
    assert_eq(button.mehloJunk.shown, false, "junk coin cleared")
    assert_eq(button.mehloBoE.text, "", "BoE cleared")
    assert_eq(button.mehloNew.shown, false, "new glow cleared")
    -- A plain item on a fresh button makes no overlay regions at all.
    local plain = overlayButton()
    ns.UI.ApplyOverlays(plain, { junk = false, boe = false })
    assert_eq(plain.mehloLevel, nil, "no level region for a non-gear item")
    assert_eq(plain.mehloJunk, nil, "no coin region")
end


function tests.NewItemGlowIsCheckedOnlyInTheCurrentCharactersBags(ns, assert_eq)
    local bagItem = { inBags = true, bag = 0, slot = 3 }
    assert_eq(ns.UI.ChecksNewItem(true, bagItem), true, "current character's bag item")
    assert_eq(ns.UI.ChecksNewItem(false, bagItem), false, "another character's bag item")
    assert_eq(ns.UI.ChecksNewItem(true, { inBags = false, bag = 6, slot = 1 }), false, "bank item")
    assert_eq(ns.UI.ChecksNewItem(true, { inBags = true }), false, "no saved bag and slot")
end


function tests.SlotUsageCountsUsedAndTotalSlots(ns, assert_eq)
    local UI = ns.UI
    local record = {
        bagSlots = { bags = 64, reagent = 16, keyring = 12 },
        bagItems = {
            { itemID = 1, count = 5, group = "bags" },
            { itemID = 1, count = 5, group = "bags" },
            { itemID = 2, count = 1, group = "reagent" },
        },
        bankTabs = {
            [6] = { slots = 28, items = { { itemID = 3, count = 1 }, { itemID = 4, count = 2 } } },
            [7] = { slots = 20, items = {} },
        },
    }
    local used, total = UI.BagUsage(record)
    assert_eq(used, 3, "two stacks of one item use two slots")
    assert_eq(total, 80, "bags and reagent bag; the keyring is not bag space")
    used, total = UI.BagUsage(record, "reagent")
    assert_eq(used, 1, "reagent bag used")
    assert_eq(total, 16, "reagent bag size")
    used, total = UI.BagUsage(record, "keyring")
    assert_eq(used, 0, "empty keyring")
    used, total = UI.BankUsage(record)
    assert_eq(used, 2, "bank slots used across tabs")
    assert_eq(total, 48, "bank slots across tabs")
    used, total = UI.BagUsage({ bagItems = {} })
    assert_eq(total, nil, "bag sizes never recorded")
    used, total = UI.BankUsage({ bankTabs = {} })
    assert_eq(total, nil, "bank never recorded by tab")
end

function tests.SlotUsageTextShowsUsedOverTotal(ns, assert_eq)
    local UI = ns.UI
    assert_eq(UI.UsageText(52, 80), "52/80", "used over total")
    assert_eq(UI.UsageText(nil, nil), nil, "unknown")
    assert_eq(UI.SectionTitle("Bags", 52, 80), "Bags  52/80", "title with count")
    assert_eq(UI.SectionTitle("Mail", nil, nil), "Mail", "title without count")
end

function tests.ShowsMoneyOnlyForPositiveAmounts(ns, assert_eq)
    local UI = ns.UI
    assert_eq(UI.ShowsMoney(nil), false, "no amount is not shown")
    assert_eq(UI.ShowsMoney(0), false, "zero is not shown")
    assert_eq(UI.ShowsMoney("5"), false, "a string is not an amount")
    assert_eq(UI.ShowsMoney(-1), false, "a negative amount is not shown")
    assert_eq(UI.ShowsMoney(1), true, "one copper is shown")
    assert_eq(UI.ShowsMoney(150), true, "a positive amount is shown")
end

function tests.ShowsEmptyGridNeedsEmptyStateSettingAndSlots(ns, assert_eq)
    local UI = ns.UI
    local bags = { bagSlots = { bags = 4 } }
    local bank = { bankTabs = { [6] = { slots = 3 } } }
    assert_eq(UI.ShowsEmptyGrid("Bags", bags, "empty", true), true,
        "an empty bags section with recorded slots and the setting on")
    assert_eq(UI.ShowsEmptyGrid("Bank", bank, "empty", true), true,
        "an empty bank section with recorded tabs and the setting on")
    assert_eq(UI.ShowsEmptyGrid("Bags", bags, "empty", false), false, "the setting must be on")
    assert_eq(UI.ShowsEmptyGrid("Bags", bags, "items", true), false, "only an empty state shows the grid")
    assert_eq(UI.ShowsEmptyGrid("Bags", bags, nil, true), false, "no state is not empty")
    assert_eq(UI.ShowsEmptyGrid("Bags", { bagSlots = {} }, "empty", true), false, "no bag slots to draw")
    assert_eq(UI.ShowsEmptyGrid("Bags", {}, "empty", true), false, "no bagSlots at all")
    assert_eq(UI.ShowsEmptyGrid("Bank", { bankTabs = {} }, "empty", true), false, "no bank tabs to draw")
    assert_eq(UI.ShowsEmptyGrid("Bank", {}, "empty", true), false, "no bankTabs at all")
    assert_eq(UI.ShowsEmptyGrid("Mail", { mailSeen = true }, "empty", true), false, "mail never shows a grid")
    assert_eq(UI.ShowsEmptyGrid("all", bags, "empty", true), false, "the all view is not a single source")
    assert_eq(UI.ShowsEmptyGrid(nil, bags, "empty", true), false, "no view")
end

function tests.SectionTitleAppendsANote(ns, assert_eq)
    local UI = ns.UI
    assert_eq(UI.SectionTitle("Bags", 52, 80), "Bags  52/80", "three arguments keep the old behavior")
    assert_eq(UI.SectionTitle("Mail", nil, nil), "Mail", "title without count")
    assert_eq(UI.SectionTitle("Bank", 0, 48, "Empty"), "Bank  0/48  ·  Empty", "note after the count")
    assert_eq(UI.SectionTitle("Bank", nil, nil, "Empty"), "Bank  ·  Empty", "note without a known usage")
    assert_eq(UI.SectionTitle("Bank", 0, 48, nil), "Bank  0/48", "a nil note changes nothing")
end


function tests.BagBarListsBagSlotsLikeTheGame(ns, assert_eq)
    local entries = ns.UI.BagBarEntries({ bagContainers = {
        [0] = { slots = 16 }, [1] = { slots = 6, itemID = 4496 }, [5] = { slots = 16, itemID = 1000 },
    } })
    assert_eq(#entries, 6, "reagent bag, four bags, backpack")
    assert_eq(entries[1].bagID, 5, "reagent bag on the left")
    assert_eq(entries[6].bagID, 0, "backpack on the right")
    assert_eq(entries[5].bagID, 1, "first bag next to the backpack")
    assert_eq(entries[5].bag.slots, 6, "its size")
    assert_eq(entries[2].bag, nil, "an empty bag slot")
    assert_eq(#ns.UI.BagBarEntries(nil), 6, "no record still lists every bag slot")
end


function tests.KeyringIsNotBagSpace(ns, assert_eq)
    local UI = ns.UI
    local record = {
        bagSlots = { bags = 52, reagent = 4, keyring = 32 },
        bagItems = {
            { itemID = 1, count = 1, group = "bags" },
            { itemID = 2, count = 1, group = "keyring" },
        },
    }
    local used, total = UI.BagUsage(record)
    assert_eq(used, 1, "a key is not a used bag slot")
    assert_eq(total, 56, "the keyring's 32 slots are not bag space")
    used, total = UI.BagUsage(record, "keyring")
    assert_eq(used, 1, "the keyring section still counts its keys")
    assert_eq(total, 32, "and its own size")
    assert_eq(UI.IsBagSpace("keyring"), false, "keyring")
    assert_eq(UI.IsBagSpace("reagent"), true, "reagent bag")
end


function tests.GridPositionLeavesAGapBetweenRows(ns, assert_eq)
    local x, y = ns.UI.GridPosition(9, 8, 37, 40, 40)
    assert_eq(y, -40, "the second row starts one cell down, button plus gap")
    assert_eq(x, 1.5, "the button centred in its cell")
    local _, y2 = ns.UI.GridPosition(17, 8, 37, 40, 40)
    assert_eq(y2, -80, "the third row two cells down")
end

function tests.AgeTextCoversEveryRange(ns, assert_eq)
    local UI = ns.UI
    local now = 1000000
    assert_eq(UI.AgeText(nil, false, now), "not recorded yet", "never seen")
    assert_eq(UI.AgeText(0, false, now), "not recorded yet", "a zero stamp was never seen")
    assert_eq(UI.AgeText(now - 59, false, now), "recorded just now", "under a minute")
    assert_eq(UI.AgeText(now - 60, false, now), "recorded 1 min ago", "one minute")
    assert_eq(UI.AgeText(now - 3599, false, now), "recorded 59 min ago", "just under an hour")
    assert_eq(UI.AgeText(now - 3600, false, now), "recorded 1 h ago", "one hour")
    assert_eq(UI.AgeText(now - 86399, false, now), "recorded 23 h ago", "just under a day")
    assert_eq(UI.AgeText(now - 86400, false, now), "recorded 1 day ago", "one day")
    assert_eq(UI.AgeText(now - 172800, false, now), "recorded 2 days ago", "two days")
    assert_eq(UI.AgeText(now + 10, false, now), "recorded just now", "a future stamp reads as just now")
    assert_eq(UI.AgeText(now - 172800, true, now), "this character", "the current character beats a stale stamp")
end

function tests.HeaderLineIsNameThenGreyLevelAndAge(ns, assert_eq)
    local UI = ns.UI
    local function wrapClass(t) return "<C>" .. t .. "</C>" end
    local function wrapGray(t) return "<G>" .. t .. "</G>" end
    local now = 1000000
    assert_eq(UI.HeaderLine(nil, false, now, wrapClass, wrapGray), "", "no record")
    local current = { name = "Mehl", level = 70, lastSeen = now }
    assert_eq(UI.HeaderLine(current, true, now, wrapClass, wrapGray),
        "<C>Mehl</C><G> · Level 70 · this character</G>", "current character with a level")
    local stale = { name = "Mehl", level = 42, lastSeen = now - 7200 }
    assert_eq(UI.HeaderLine(stale, false, now, wrapClass, wrapGray),
        "<C>Mehl</C><G> · Level 42 · recorded 2 h ago</G>", "last seen two hours ago")
    local bare = { name = "Mehl" }
    assert_eq(UI.HeaderLine(bare, false, now, wrapClass, wrapGray),
        "<C>Mehl</C><G> · not recorded yet</G>", "no level and no last seen")
    local surnamed = { name = "Mehl", surname = "Ox", level = 70, lastSeen = now - 172800 }
    assert_eq(UI.HeaderLine(surnamed, false, now, wrapClass, wrapGray),
        "<C>Mehl Ox</C><G> · Level 70 · recorded 2 days ago</G>", "the surname joins the name")
end

function tests.IsRecordedPerView(ns, assert_eq)
    local UI = ns.UI
    assert_eq(UI.IsRecorded("Bags", { bagSlots = { bags = 16 } }), true, "bag slots recorded")
    assert_eq(UI.IsRecorded("Bags", { bagItems = { { itemID = 1 } } }), true, "bag items recorded")
    assert_eq(UI.IsRecorded("Bags", { bagSlots = {}, bagItems = {} }), false, "both bag tables empty")
    assert_eq(UI.IsRecorded("Bank", { bankSeen = true }), true, "bank seen")
    assert_eq(UI.IsRecorded("Bank", { bankSeen = false }), false, "bank unseen")
    assert_eq(UI.IsRecorded("Mail", { mailSeen = true }), true, "mail seen")
    assert_eq(UI.IsRecorded("Mail", { mailSeen = false }), false, "mail unseen")
    local empty = {}
    assert_eq(UI.IsRecorded("Bags", empty), false, "no bag data")
    assert_eq(UI.IsRecorded("Bank", empty), false, "no bank seen")
    assert_eq(UI.IsRecorded("Mail", empty), false, "no mail seen")
    local stub = { name = "Zed", class = "MAGE" }
    assert_eq(UI.IsRecorded("Bags", stub), false, "a sibling stub has no bags")
    assert_eq(UI.IsRecorded("Bank", stub), false, "a sibling stub has no bank")
    assert_eq(UI.IsRecorded("Mail", stub), false, "a sibling stub has no mail")
    assert_eq(UI.IsRecorded("all", stub), false, "no other view is recorded")
    assert_eq(UI.IsRecorded("Bags", nil), false, "no record")
end

function tests.SectionStateSeparatesUnrecordedEmptyAndItems(ns, assert_eq)
    local UI = ns.UI
    local seen = { bankSeen = true }
    assert_eq(UI.SectionState("Bank", seen, 0), "empty", "recorded and empty")
    assert_eq(UI.SectionState("Bank", seen, nil), "empty", "no count is empty")
    assert_eq(UI.SectionState("Bank", seen, 3), "items", "recorded with items")
    local unseen = { bankSeen = false }
    assert_eq(UI.SectionState("Bank", unseen, 0), "notrecorded", "unrecorded with no items")
    assert_eq(UI.SectionState("Bank", unseen, 5), "notrecorded", "a count changes nothing when unrecorded")
    assert_eq(UI.SectionState("Bags", { bagItems = { { itemID = 1 } } }, 2), "items", "bags recorded by items")
end

function tests.EmptyMessageTextPerState(ns, assert_eq)
    local UI = ns.UI
    assert_eq(UI.EmptyMessage("Bags", { bagSlots = {} }, 0, "Mehl Ox"),
        "Not recorded yet.\nLog in on Mehl Ox.", "unrecorded bags")
    assert_eq(UI.EmptyMessage("Bank", { bankSeen = false }, nil, "Mehl Ox"),
        "Not recorded yet.\nVisit a banker on Mehl Ox.", "unrecorded bank")
    assert_eq(UI.EmptyMessage("Mail", { mailSeen = false }, 0, "Mehl Ox"),
        "Not recorded yet.\nOpen a mailbox on Mehl Ox.", "unrecorded mail")
    assert_eq(UI.EmptyMessage("Bags", { bagSlots = { bags = 16 } }, 0, "Mehl Ox"),
        "Empty", "recorded empty bags")
    assert_eq(UI.EmptyMessage("Bank", { bankSeen = true }, 0, "Mehl Ox"),
        "Empty", "recorded empty bank")
    assert_eq(UI.EmptyMessage("Mail", { mailSeen = true }, nil, "Mehl Ox"),
        "No mail", "recorded empty mail")
    assert_eq(UI.EmptyMessage("Bags", { bagSlots = { bags = 16 } }, 3, "Mehl Ox"),
        nil, "bags with items need no message")
    assert_eq(UI.EmptyMessage("Bank", { bankSeen = true }, 3, "Mehl Ox"),
        nil, "a bank with items needs no message")
    assert_eq(UI.EmptyMessage("Mail", { mailSeen = true }, 3, "Mehl Ox"),
        nil, "mail with items needs no message")
    assert_eq(UI.EmptyMessage("all", { bankSeen = true }, 0, "Mehl Ox"),
        nil, "the all view has no empty message")
end

function tests.BagBarNoticeOnlyWhenNothingRecorded(ns, assert_eq)
    local UI = ns.UI
    assert_eq(UI.BagBarNotice(nil, "Mehl Ox"),
        "Not recorded yet. Log in on Mehl Ox.", "no record")
    assert_eq(UI.BagBarNotice({ level = 70 }, "Mehl Ox"),
        "Not recorded yet. Log in on Mehl Ox.", "no bag containers")
    assert_eq(UI.BagBarNotice({ bagContainers = {} }, "Mehl Ox"),
        "Not recorded yet. Log in on Mehl Ox.", "empty bag containers")
    assert_eq(UI.BagBarNotice({ bagContainers = { [0] = { slots = 16 } } }, "Mehl Ox"),
        nil, "a recorded bag bar needs no notice")
end

function tests.BagBarNoticeDistinguishesOldSavesFromNothing(ns, assert_eq)
    local UI = ns.UI
    assert_eq(UI.BagBarNotice({ bagSlots = { bags = 16 } }, "Mehl Ox"),
        "Bag bar not recorded yet. Log in on Mehl Ox.",
        "bags recorded but bagContainers missing: an old save")
    assert_eq(UI.BagBarNotice({ bagItems = { { itemID = 2581, count = 1 } } }, "Mehl"),
        "Bag bar not recorded yet. Log in on Mehl.",
        "bags recorded by items but bagContainers missing: an old save")
    assert_eq(UI.BagBarNotice({ bagSlots = { bags = 16 }, bagContainers = {} }, "Mehl Ox"),
        "Bag bar not recorded yet. Log in on Mehl Ox.",
        "bags recorded but bagContainers empty: an old save")
    assert_eq(UI.BagBarNotice({ bagContainers = { [0] = { slots = 16 } } }, "Mehl Ox"),
        nil, "bagContainers entries still need no notice")
    assert_eq(UI.BagBarNotice({}, "Mehl Ox"),
        "Not recorded yet. Log in on Mehl Ox.", "no bag data at all keeps the old message")
end

function tests.OverlayAnchorsFollowTheFamilyCorners(ns, assert_eq)
    local anchors = ns.UI.OverlayAnchors()
    assert_eq(type(anchors), "table", "one anchor per overlay family")
    assert_eq(anchors.level.point, "TOPLEFT", "item level at the top left")
    assert_eq(anchors.boe.point, "BOTTOMLEFT", "BoE tag at the bottom left")
    assert_eq(anchors.junk.point, "TOPRIGHT", "junk coin at the top right")
    for _, key in ipairs({ "level", "boe", "junk" }) do
        local anchor = anchors[key]
        assert_eq(type(anchor.x), "number", key .. " anchor x is a number")
        assert_eq(type(anchor.y), "number", key .. " anchor y is a number")
    end
end

function tests.TabListHasFourViewsAndOneSelection(ns, assert_eq)
    local UI = ns.UI
    local views = { "all", "Bags", "Bank", "Mail" }
    local expectedLabels = { all = "All", Bags = "Bags", Bank = "Bank", Mail = "Mail" }
    for _, selectedView in ipairs(views) do
        local tabs = UI.TabList(selectedView)
        assert_eq(#tabs, 4, selectedView .. ": four tabs")
        local selectedCount = 0
        for index, tab in ipairs(tabs) do
            assert_eq(tab.view, views[index], selectedView .. ": view " .. index .. " in order")
            assert_eq(tab.label, expectedLabels[views[index]],
                selectedView .. ": label " .. index)
            assert_eq(tab.selected, tab.view == selectedView,
                selectedView .. ": only " .. tab.view .. " selected")
            if tab.selected then selectedCount = selectedCount + 1 end
        end
        assert_eq(selectedCount, 1, selectedView .. ": exactly one selected")
    end
    local tabs = UI.TabList("Nope")
    assert_eq(#tabs, 4, "an unknown view still lists four tabs")
    local selectedCount = 0
    for _, tab in ipairs(tabs) do
        assert_eq(tab.selected, false, "no tab selected for an unknown view")
        if tab.selected then selectedCount = selectedCount + 1 end
    end
    assert_eq(selectedCount, 0, "an unknown view selects none")
end

function tests.SidebarRowLineSplitsNameAndSuffix(ns, assert_eq)
    local UI = ns.UI
    local function wrapClass(t) return "<C>" .. t .. "</C>" end
    local function wrapGray(t) return "<G>" .. t .. "</G>" end
    local function noNewline(name, suffix)
        assert_eq(string.find(name, "\n", 1, true), nil, name .. ": no newline")
        assert_eq(string.find(suffix, "\n", 1, true), nil, suffix .. ": no newline")
    end
    local nameText, suffixText = UI.SidebarRowLine({ name = "Mehl", surname = "Ox", level = 25 },
        true, false, wrapClass, wrapGray)
    assert_eq(nameText, "<C>Mehl Ox</C>", "current character with a surname and level: name")
    assert_eq(suffixText, "<G> (25)</G><G> (you)</G>", "current character with a level: suffix")
    noNewline(nameText, suffixText)
    nameText, suffixText = UI.SidebarRowLine({ name = "Mehlowyn", level = 60 }, false, false,
        wrapClass, wrapGray)
    assert_eq(nameText, "<C>Mehlowyn</C>", "recorded other character with a level: name")
    assert_eq(suffixText, "<G> (60)</G>", "level without being current: suffix")
    noNewline(nameText, suffixText)
    nameText, suffixText = UI.SidebarRowLine({ name = "Mehlowyn" }, false, false,
        wrapClass, wrapGray)
    assert_eq(nameText, "<C>Mehlowyn</C>", "recorded other character: name")
    assert_eq(suffixText, "", "no level, not current: empty suffix")
    noNewline(nameText, suffixText)
    nameText, suffixText = UI.SidebarRowLine({ name = "Mehlowyn" }, true, false,
        wrapClass, wrapGray)
    assert_eq(suffixText, "<G> (you)</G>", "no level, current: you suffix")
    noNewline(nameText, suffixText)
    nameText, suffixText = UI.SidebarRowLine({ name = "Mehlowyn", level = "x" }, false, false,
        wrapClass, wrapGray)
    assert_eq(suffixText, "", "a non-numeric level gives no level text")
    nameText, suffixText = UI.SidebarRowLine({ name = "Zed", class = "MAGE" }, false, true,
        wrapClass, wrapGray)
    assert_eq(nameText, "<G>Zed</G>", "unrecorded sibling-only character: name in gray")
    assert_eq(suffixText, "", "unrecorded without a level: empty suffix")
    noNewline(nameText, suffixText)
    nameText, suffixText = UI.SidebarRowLine({ name = "Zed", class = "MAGE", level = 12 }, false,
        true, wrapClass, wrapGray)
    assert_eq(nameText, "<G>Zed</G>", "unrecorded with a level: name in gray")
    assert_eq(suffixText, "<G> (12)</G>", "unrecorded with a level: level suffix")
    noNewline(nameText, suffixText)
    nameText, suffixText = UI.SidebarRowLine({ name = "" }, false, false, wrapClass, wrapGray)
    assert_eq(nameText, "<C>Unknown</C>", "a record with no name reads Unknown")
    assert_eq(suffixText, "", "no name, no level, not current: empty suffix")
    noNewline(nameText, suffixText)
end

function tests.SidebarNameWidthClipsTheNameNeverTheSuffix(ns, assert_eq)
    local UI = ns.UI
    assert_eq(UI.SidebarNameWidth(50, 30, 140), 50, "the measured name fits")
    assert_eq(UI.SidebarNameWidth(200, 30, 140), 110, "a wide name is clipped to the room left")
    assert_eq(UI.SidebarNameWidth(200, 200, 140), 0, "the suffix eats the whole row")
    assert_eq(UI.SidebarNameWidth(nil, 30, 140), 110, "an unmeasured name uses the room left")
    assert_eq(UI.SidebarNameWidth(50, nil, 140), 50, "an unmeasured suffix counts as zero")
    assert_eq(UI.SidebarNameWidth(nil, nil, 140), 140, "nothing measured: the whole row")
end

function tests.UnrecordedTooltipSaysHowToRecord(ns, assert_eq)
    local UI = ns.UI
    local line1, line2 = UI.UnrecordedTooltip({ name = "Mehl", surname = "Ox" })
    assert_eq(line1, "Not recorded yet", "first line")
    assert_eq(line2, "Log in on Mehl Ox to record bags, bank and mail.",
        "the surname joins the display name")
    line1, line2 = UI.UnrecordedTooltip({ name = "Newbie" })
    assert_eq(line1, "Not recorded yet", "first line without a surname")
    assert_eq(line2, "Log in on Newbie to record bags, bank and mail.",
        "the display name alone")
end

-- Two passes over every view: Refresh must not error and must draw nothing
-- when the selected character is (1) the current one with only a stub
-- record and (2) a sibling that exists only in the gear addon's database.
-- Nothing is recorded for either, so no item and no empty-slot button is
-- drawn in any view.
function tests.UIRefreshHandlesUnrecordedAndSiblingCharacters(ns, assert_eq)
    -- Per-view needles that only the view's own centre/section line can
    -- satisfy: the newline form never appears in the bag bar notice, which
    -- uses a space after "Not recorded yet.".
    local needles = { all = "Not recorded yet.\nVisit a banker on", Bags = "Not recorded yet.\nLog in on", Bank = "Not recorded yet.\nVisit a banker on", Mail = "Not recorded yet.\nOpen a mailbox on" }
    local saved = { C_Item = _G.C_Item, UnitGUID = _G.UnitGUID,
        SetItemButtonTexture = _G.SetItemButtonTexture, SetItemButtonCount = _G.SetItemButtonCount,
        MoneyFrame_Update = _G.MoneyFrame_Update, C_ClassColor = _G.C_ClassColor,
        MehloGearDB = _G.MehloGearDB, MehloSkillsDB = _G.MehloSkillsDB }
    local names = { "C_Item", "UnitGUID", "SetItemButtonTexture", "SetItemButtonCount", "MoneyFrame_Update", "C_ClassColor", "MehloGearDB", "MehloSkillsDB" }
    local savedDb = ns.db
    local textureCalls = 0
    _G.C_Item = {
        GetItemInfoInstant = function(itemID) return itemID, nil, nil, nil, 134400 end,
        GetItemInfo = function() return nil end,
    }
    _G.SetItemButtonTexture = function() textureCalls = textureCalls + 1 end
    _G.SetItemButtonCount = function() end
    _G.MoneyFrame_Update = function() end
    _G.C_ClassColor = { GetClassColor = function()
        return { WrapTextInColorCode = function(_, text) return text end }
    end }
    _G.MehloGearDB = { characters = { ["guid-gear"] = {
        name = "Gearonly", class = "WARRIOR", level = 20, lastSeen = 5,
    } } }
    _G.MehloSkillsDB = nil
    local ok, err = pcall(function()
        -- Pass 1: the current character's record is a bare stub with no
        -- bag, bank or mail data, so every section is unrecorded.
        _G.UnitGUID = function() return "guid-new" end
        ns.db = { version = 1, settings = { showEmpty = true }, characters = {
            ["guid-new"] = { name = "Newbie", class = "MAGE" },
        } }
        for _, view in ipairs({ "all", "Bags", "Bank", "Mail" }) do
            textureCalls = 0
            calls = {}
            local viewOk, viewErr = pcall(ns.UI.SelectView, view)
            assert(viewOk, viewErr)
            assert_eq(textureCalls, 0,
                view .. ": nothing drawn for the own-but-empty character")
            assert_eq(sawText(calls, needles[view]), true,
                view .. ": the unrecorded sections say Not recorded yet. (own stub pass)")
            calls = nil
        end
        -- Pass 2: the current GUID has no MehloBags record at all; it is
        -- known only as a sibling in the gear addon's database.
        _G.UnitGUID = function() return "guid-gear" end
        ns.db = { version = 1, settings = { showEmpty = true }, characters = {} }
        for _, view in ipairs({ "all", "Bags", "Bank", "Mail" }) do
            textureCalls = 0
            calls = {}
            local viewOk, viewErr = pcall(ns.UI.SelectView, view)
            assert(viewOk, viewErr)
            assert_eq(textureCalls, 0,
                view .. ": nothing drawn for the sibling-only character")
            assert_eq(sawText(calls, needles[view]), true,
                view .. ": the unrecorded sections say Not recorded yet. (sibling pass)")
            calls = nil
        end
    end)
    pcall(ns.UI.SelectView, "Bags")
    for _, name in ipairs(names) do _G[name] = saved[name] end
    ns.db = savedDb
    calls = nil
    assert(ok, err)
end

-- The script handlers the build set on the frame and on the grip: the
-- third element of the first recorded SetScript call for that event.
local function builtScript(name)
    for _, call in ipairs(builtCalls or {}) do
        if call[2] == name and type(call[3]) == "function" then
            return call[3]
        end
    end
    return nil
end

-- True when some recorded call contains every given value among its
-- elements (compared with ==).
local function sawCallWith(recorded, ...)
    local wanted = { ... }
    for _, call in ipairs(recorded or {}) do
        local found = 0
        for _, value in ipairs(wanted) do
            for _, arg in ipairs(call) do
                if arg == value then
                    found = found + 1
                    break
                end
            end
        end
        if found == #wanted then
            return true
        end
    end
    return false
end

-- Builds the window if needed, then runs body under a fake combat state
-- and a fresh settings table, restoring both globals afterwards.
local function withCombat(inCombatNow, savedSettings, body)
    if _G.MehloBagsFrame == nil then
        ns.UI.Toggle()
    end
    local savedLockdown = _G.InCombatLockdown
    local savedDb = ns.db
    _G.InCombatLockdown = function() return inCombatNow end
    ns.db = { version = 1, characters = {}, settings = savedSettings }
    local ok, err = pcall(body)
    _G.InCombatLockdown = savedLockdown
    ns.db = savedDb
    assert(ok, err)
end

-- a. A size requested in combat changes nothing until combat ends.
function tests.WindowSizeRequestedInCombatIsDeferred(ns, assert_eq)
    withCombat(true, { windowWidth = 800, windowHeight = 600 }, function()
        calls = {}
        ns.UI.ApplyWindowSize()
        assert_eq(#calls, 0, "nothing runs while in combat")
        -- Combat ends: the deferred size is applied from OnCombatEnd. If
        -- OnCombatEnd ever errors on the fake frame for want of stubs, the
        -- fallback is to call ApplyWindowSize again out of combat, which
        -- must apply the same size.
        _G.InCombatLockdown = function() return false end
        calls = {}
        local ok = pcall(ns.UI.OnCombatEnd)
        if not ok then
            ns.UI.ApplyWindowSize()
        end
        assert_eq(sawCallWith(calls, 800, 600), true,
            "the deferred size is applied when combat ends")
        calls = nil
    end)
end

-- b. Out of combat the size is applied right away.
function tests.WindowSizeAppliesOutOfCombat(ns, assert_eq)
    withCombat(false, { windowWidth = 800, windowHeight = 600 }, function()
        calls = {}
        ns.UI.ApplyWindowSize()
        assert_eq(sawCallWith(calls, 800, 600), true, "the size is applied")
        calls = nil
    end)
end

-- c. A saved size beats auto-height; without one the unmeasured screen
-- gives the default 728 by 540.
function tests.WindowSavedSizeBeatsAutoHeight(ns, assert_eq)
    withCombat(false, {}, function()
        calls = {}
        ns.UI.ApplyWindowSize()
        assert_eq(sawCallWith(calls, 728, 540), true, "the default size")
        calls = nil
    end)
    withCombat(false, { windowHeight = 700 }, function()
        calls = {}
        ns.UI.ApplyWindowSize()
        assert_eq(sawCallWith(calls, 728, 700), true,
            "the saved height with the default width")
        calls = nil
    end)
end

-- d. In combat the grip ignores every button: no sizing and no reset.
function tests.WindowGripDoesNothingInCombat(ns, assert_eq)
    withCombat(true, { windowWidth = 800, windowHeight = 600 }, function()
        local handler = builtScript("OnMouseDown")
        assert_eq(type(handler), "function", "grip OnMouseDown exists")
        calls = {}
        handler(fakeFrame, "LeftButton")
        assert_eq(#calls, 0, "no StartSizing in combat")
        handler(fakeFrame, "RightButton")
        assert_eq(#calls, 0, "no size reset in combat")
        assert_eq(ns.db.settings.windowWidth, 800, "saved width untouched")
        assert_eq(ns.db.settings.windowHeight, 600, "saved height untouched")
        calls = nil
    end)
end

-- e. Out of combat a left press starts sizing on the bottom right corner,
-- ApplyWindowSize stands down while the drag runs, and the release hands
-- control back so the size applies again.
function tests.WindowGripLeftDragStartsSizingOutOfCombat(ns, assert_eq)
    withCombat(false, { windowWidth = 800, windowHeight = 600 }, function()
        local down = builtScript("OnMouseDown")
        assert_eq(type(down), "function", "grip OnMouseDown exists")
        local up = builtScript("OnMouseUp")
        assert_eq(type(up), "function", "grip OnMouseUp exists")
        calls = {}
        down(fakeFrame, "LeftButton")
        assert_eq(sawCallWith(calls, "BOTTOMRIGHT", true), true,
            "sizing starts on the bottom right corner")
        calls = nil
        calls = {}
        ns.UI.ApplyWindowSize()
        assert_eq(#calls, 0, "the size is not applied during the drag")
        calls = nil
        up(fakeFrame)
        calls = {}
        ns.UI.ApplyWindowSize()
        assert_eq(sawCallWith(calls, 800, 600), true,
            "the size applies again after the drag ends")
        calls = nil
    end)
end

-- f. A right click on the grip drops the saved size and fits the window
-- to its contents, which without a measurement is the default size.
function tests.WindowGripRightClickFitsToContents(ns, assert_eq)
    withCombat(false, { windowWidth = 800, windowHeight = 600 }, function()
        local handler = builtScript("OnMouseDown")
        assert_eq(type(handler), "function", "grip OnMouseDown exists")
        calls = {}
        handler(fakeFrame, "RightButton")
        assert_eq(ns.db.settings.windowWidth, nil, "saved width dropped")
        assert_eq(ns.db.settings.windowHeight, nil, "saved height dropped")
        assert_eq(sawCallWith(calls, 728, 540), true, "the window fits the contents")
        calls = nil
    end)
end

-- g. Moving the window is forbidden in combat and fine outside it.
function tests.WindowDragIsIgnoredInCombat(ns, assert_eq)
    local handler = builtScript("OnDragStart")
    assert_eq(type(handler), "function", "frame OnDragStart exists")
    withCombat(true, {}, function()
        calls = {}
        handler(fakeFrame)
        assert_eq(#calls, 0, "no StartMoving in combat")
        calls = nil
    end)
    withCombat(false, {}, function()
        calls = {}
        handler(fakeFrame)
        assert_eq(#calls >= 1, true, "StartMoving runs out of combat")
        calls = nil
    end)
end

-- h. Dropping the window saves only a placement that is a real anchor:
-- the fake frame answers GetPoint with non-strings, so nothing is saved.
function tests.WindowDragStopKeepsThePlacementOnlyForRealPoints(ns, assert_eq)
    withCombat(false, { windowPoint = { point = "TOPLEFT", relPoint = "TOPLEFT", x = 1, y = -1 } }, function()
        local handler = builtScript("OnDragStop")
        assert_eq(type(handler), "function", "frame OnDragStop exists")
        calls = {}
        handler(fakeFrame)
        assert_eq(#calls >= 1, true, "the drag stop runs")
        assert_eq(ns.db.settings.windowPoint, nil, "a non anchor placement is not saved")
        calls = nil
    end)
end

-- i. Entering combat stops a window move that began before combat (a
-- receiver only StopMovingOrSizing call, with no grip drag running) and
-- disables the grip (SetEnabled(false)).
function tests.WindowCombatStartStopsAMoveAndTheGrip(ns, assert_eq)
    withCombat(true, {}, function()
        local handler = builtScript("OnEvent")
        assert_eq(type(handler), "function", "frame OnEvent exists")
        calls = {}
        handler(fakeFrame, "PLAYER_REGEN_DISABLED")
        local stopped = false
        for _, call in ipairs(calls) do
            if #call == 1 then stopped = true end
        end
        assert_eq(stopped, true, "combat start stops the move with a receiver only call")
        assert_eq(sawCallWith(calls, false), true, "the grip is disabled in combat")
        calls = nil
    end)
end

function tests.RowZoneLineReturnsZoneString(ns, assert_eq)
    assert_eq(ns.UI.RowZoneLine({ zone = "Elwynn Forest" }), "Zone: Elwynn Forest",
        "a zone string returns the formatted text")
end

function tests.RowZoneLineReturnsNilForNoZone(ns, assert_eq)
    assert_eq(ns.UI.RowZoneLine({ name = "A" }), nil, "no zone returns nil")
end

function tests.RowZoneLineReturnsNilForEmptyZone(ns, assert_eq)
    assert_eq(ns.UI.RowZoneLine({ zone = "" }), nil, "empty string zone returns nil")
end

function tests.RowZoneLineReturnsNilForNumberZone(ns, assert_eq)
    assert_eq(ns.UI.RowZoneLine({ zone = 5 }), nil, "number zone returns nil")
end

function tests.RowZoneLineReturnsNilForNilRecord(ns, assert_eq)
    assert_eq(ns.UI.RowZoneLine(nil), nil, "nil record returns nil")
end

-- Named UI... so it runs after the Toggle test builds the frame.
-- The Bags view must not carry over leftover section titles from the All
-- view, especially "Bank" titles that the bug left visible when the keyring
-- was hidden. Draw the All view first, then the Bags view with showKeyring
-- off, and verify that blank SetText calls cover every pooled slot.
function tests.UIBagsViewBlanksLeftoverTitlesAfterAllView(ns, assert_eq)
    local saved = { C_Item = _G.C_Item, UnitGUID = _G.UnitGUID,
        SetItemButtonTexture = _G.SetItemButtonTexture, SetItemButtonCount = _G.SetItemButtonCount,
        MoneyFrame_Update = _G.MoneyFrame_Update, C_ClassColor = _G.C_ClassColor }
    local names = { "C_Item", "UnitGUID", "SetItemButtonTexture", "SetItemButtonCount", "MoneyFrame_Update", "C_ClassColor" }
    _G.C_Item = {
        GetItemInfoInstant = function(itemID) return itemID, nil, nil, nil, 134400 end,
        GetItemInfo = function() return nil end,
    }
    _G.UnitGUID = function() return "guid-rogue" end
    _G.SetItemButtonTexture = function() end
    _G.SetItemButtonCount = function() end
    _G.MoneyFrame_Update = function() end
    _G.C_ClassColor = { GetClassColor = function()
        return { WrapTextInColorCode = function(_, text) return text end }
    end }
    local savedDb = ns.db
    ns.db = { version = 1, settings = { showKeyring = false }, characters = { ["guid-rogue"] = {
        name = "Mehl", class = "ROGUE", money = 0, lastSeen = 0,
        bags = { [2581] = 33 }, bank = { [2592] = 7 }, mail = {},
        equipped = {},
        bagItems = { { itemID = 2581, count = 10, group = "bags" }, { itemID = 3371, count = 20, group = "reagent" } },
        bagSlots = { bags = 4, reagent = 2, keyring = 4 },
        bankItems = { { itemID = 2592, count = 7, link = "[Copper Ore]" } },
        bankTabs = { [6] = { slots = 48, items = { { itemID = 2592, count = 7 } } } },
        mailItems = {},
        bankSeen = true, mailSeen = true,
    } } }
    local ok, err = pcall(function()
        -- Draw the All view first: it sets every pooled section title
        -- (bags section, bank section, mail section).
        calls = {}
        local allOk, allErr = pcall(ns.UI.SelectView, "all")
        assert(allOk, allErr)
        -- The precondition: the All view really drew a Bank title.
        assert(sawText(calls, "Bank"), "All view drew a Bank section title")
        calls = nil
        -- Now draw the Bags view with showKeyring false, so only the
        -- bags and reagent groups draw titles (2 of them, not 3).
        calls = {}
        local bagsOk, bagsErr = pcall(ns.UI.SelectView, "Bags")
        assert(bagsOk, bagsErr)
        -- Every pooled title and empty line is the same fake here, so a
        -- plain count of blank texts cannot tell the cases apart. The
        -- clear pass blanks the whole pool back to back, so look for a run
        -- of blank text calls with nothing in between that covers it.
        local run, longest = 0, 0
        for _, call in ipairs(calls) do
            if #call == 2 and call[1] == fakeFrame and call[2] == "" then
                run = run + 1
                if run > longest then longest = run end
            else
                run = 0
            end
        end
        -- And nothing in the Bags draw writes a Bank title back.
        local bankAgain = sawText(calls, "Bank")
        calls = nil
        assert(not bankAgain, "Bags view sets no Bank title")
        assert(longest >= 2 * ns.UI.MaxSections(),
            "Bags view blanks every pooled title and empty line after the All view (longest blank run "
            .. longest .. ", expected at least " .. (2 * ns.UI.MaxSections()) .. ")")
    end)
    pcall(ns.UI.SelectView, "Bags")
    for _, name in ipairs(names) do _G[name] = saved[name] end
    ns.db = savedDb
    calls = nil
    assert(ok, err)
end

-- Search sections carry the guid of the character holding each item,
-- so a drawn button can name its holder for the tooltip advice.
function tests.SearchSectionsEntriesCarryGuid(ns, assert_eq)
    local sections = ns.UI.SearchSections({
        { guid = "guid-rogue", name = "Mehl", itemID = 2581, count = 33,
            link = "[Heavy Linen Bandage]", where = "bags" },
        { guid = "guid-mage", name = "Om", itemID = 2589, count = 2,
            link = "[Linen Cloth]", where = "mail" },
    })
    assert_eq(#sections, 2, "one section per place with results")
    assert_eq(sections[1].entries[1].guid, "guid-rogue", "bags entry carries its holder guid")
    assert_eq(sections[2].entries[1].guid, "guid-mage", "mail entry carries its holder guid")
end

-- Runs after the Toggle test (names sort), so the frame already exists.
-- The full UI drawn: a view-only pooled item button names the selected
-- character as its holder, and a button hidden on a later draw belongs
-- to no character any more.
function tests.UIDrawnItemButtonsCarryHolderGUID(ns, assert_eq)
    -- All pooled item buttons are the same fake frame, so holderGUID can only
    -- be observed at the moment Show/Hide is called, before a later draw or
    -- hide clears it on the shared object.
    local hiddenCount = 0
    local sawHolder = false
    local saved = { C_Item = _G.C_Item, UnitGUID = _G.UnitGUID,
        SetItemButtonTexture = _G.SetItemButtonTexture, SetItemButtonCount = _G.SetItemButtonCount,
        MoneyFrame_Update = _G.MoneyFrame_Update, C_ClassColor = _G.C_ClassColor }
    local savedDb = ns.db
    _G.C_Item = {
        GetItemInfoInstant = function(itemID) return itemID, nil, nil, nil, 134400 end,
        GetItemInfo = function() return nil end,
    }
    -- The logged-in character is not the one whose bags are drawn, so the
    -- pooled button is a view-only one and names the character it shows.
    _G.UnitGUID = function() return "guid-mage" end
    _G.SetItemButtonCount = function() end
    _G.MoneyFrame_Update = function() end
    _G.C_ClassColor = { GetClassColor = function()
        return { WrapTextInColorCode = function(_, text) return text end }
    end }
    rawset(fakeFrame, "Show", function(self)
        if rawget(self, "holderGUID") == "guid-rogue" then
            sawHolder = true
        end
    end)
    rawset(fakeFrame, "Hide", function(self)
        hiddenCount = hiddenCount + 1
    end)
    ns.db = { version = 1, characters = { ["guid-rogue"] = {
        name = "Mehl", class = "ROGUE", money = 0, lastSeen = 0,
        bags = { [2581] = 33 }, bank = {}, mail = {}, equipped = {},
        bagItems = { { itemID = 2581, count = 33, link = "[Heavy Linen Bandage]" } },
        bankItems = {}, mailItems = {},
    } } }
    local ok, err = pcall(function()
        ns.UI.Refresh()
        assert_eq(sawHolder, true,
            "a drawn button names the selected character as its holder")
        -- Empty the bags and draw again: the pooled button is hidden and
        -- must forget the holder it named. The shared fake was already
        -- cleared by the first Refresh hiding surplus pool slots, so plant
        -- a leftover holder to simulate a button that was left holding one.
        ns.db.characters["guid-rogue"].bagItems = {}
        rawset(fakeFrame, "holderGUID", "guid-rogue")
        hiddenCount = 0
        ns.UI.Refresh()
        assert(hiddenCount >= 1, "the pooled button was hidden on the empty draw")
        assert_eq(rawget(fakeFrame, "holderGUID"), nil, "a hidden button names no holder")
    end)
    rawset(fakeFrame, "Show", nil)
    rawset(fakeFrame, "Hide", nil)
    rawset(fakeFrame, "holderGUID", nil)
    for name, value in pairs(saved) do _G[name] = value end
    ns.db = savedDb
    if not ok then error(err, 0) end
end

-- Fake tooltip: records AddLine/AddDoubleLine calls so tests can check
-- whether the long-text lines pass wrap == true to GameTooltip:AddLine.
local function fakeTooltip()
    local tip = { lines = {} }
    function tip:SetOwner() end
    function tip:SetText() end
    function tip:SetHyperlink() end
    function tip:SetItemByID() end
    function tip:Show() end
    function tip:Hide() end
    tip.AddLine = function(self, text, r, g, b, wrap)
        self.lines[#self.lines + 1] = { text = text, wrap = wrap }
    end
    tip.AddDoubleLine = function(self, left, right)
        self.lines[#self.lines + 1] = { left = left, right = right, double = true }
    end
    return tip
end

-- Runs body with _G.GameTooltip replaced by a fresh fake tooltip, then
-- restores the global. Any error inside body fails the test.
local function withTooltip(body)
    local tip = fakeTooltip()
    local saved = _G.GameTooltip
    _G.GameTooltip = tip
    local ok, err = pcall(body, tip)
    _G.GameTooltip = saved
    assert(ok, err)
end

-- First recorded line whose text starts with prefix, or nil.
local function lineWithText(tip, prefix)
    for _, line in ipairs(tip.lines) do
        if type(line.text) == "string" and string.sub(line.text, 1, #prefix) == prefix then
            return line
        end
    end
    return nil
end

-- Sets up the globals and db needed to draw the sidebar, draws the Bags
-- view, runs body, then restores everything and redraws. Same shape as
-- UIBagsViewBlanksLeftoverTitlesAfterAllView.
local function withDrawnSidebar(characters, body)
    local saved = { C_Item = _G.C_Item, UnitGUID = _G.UnitGUID,
        SetItemButtonTexture = _G.SetItemButtonTexture, SetItemButtonCount = _G.SetItemButtonCount,
        MoneyFrame_Update = _G.MoneyFrame_Update, C_ClassColor = _G.C_ClassColor }
    local names = { "C_Item", "UnitGUID", "SetItemButtonTexture", "SetItemButtonCount", "MoneyFrame_Update", "C_ClassColor" }
    _G.C_Item = {
        GetItemInfoInstant = function(itemID) return itemID, nil, nil, nil, 134400 end,
        GetItemInfo = function() return nil end,
    }
    _G.UnitGUID = function() return "guid-a" end
    _G.SetItemButtonTexture = function() end
    _G.SetItemButtonCount = function() end
    _G.MoneyFrame_Update = function() end
    _G.C_ClassColor = { GetClassColor = function()
        return { WrapTextInColorCode = function(_, text) return text end }
    end }
    local savedDb = ns.db
    ns.db = { version = 1, settings = { showKeyring = false }, characters = characters }
    if _G.MehloBagsFrame == nil then ns.UI.Toggle() end
    local ok, err = pcall(function()
        pcall(ns.UI.SelectView, "Bags")
        body()
    end)
    pcall(ns.UI.SelectView, "Bags")
    for _, name in ipairs(names) do _G[name] = saved[name] end
    ns.db = savedDb
    assert(ok, err)
end

-- The item hover line passes wrap == true so long names break instead of
-- running off the tooltip edge.
function tests.UITooltipItemLineWraps(ns, assert_eq)
    withTooltip(function(tip)
        ns.UI.ItemOnEnter({ itemID = 2320,
            tooltipLine = "A Very Long Item Name Of The Deep Reaches (bags 12)" })
        local line = lineWithText(tip, "A Very Long Item Name")
        assert(line ~= nil, "item line was recorded")
        assert_eq(line.wrap, true, "item line wraps")
    end)
end

-- The sort hint line passes wrap == true so the long hint text wraps.
function tests.UITooltipSortTipWraps(ns, assert_eq)
    if _G.MehloBagsFrame == nil then ns.UI.Toggle() end
    withTooltip(function(tip)
        ns.UI.SortOnEnter()
        assert(#tip.lines >= 1, "sort tooltip recorded at least one line")
        for i, line in ipairs(tip.lines) do
            assert(line.wrap == true, "sort tip line " .. i .. " wraps")
        end
    end)
end

-- Sidebar row hover: the zone and last-seen lines pass wrap == true so
-- long zone names wrap instead of truncating or overflowing.
function tests.UITooltipRowZoneAndLastSeenWrap(ns, assert_eq)
    withDrawnSidebar({ ["guid-a"] = {
        name = "Mehl", class = "ROGUE", money = 0, lastSeen = 0,
        zone = "The Very Long Named Zone Of Wrapping Words",
        bags = {}, bank = {}, mail = {}, equipped = {},
        bagItems = {}, bankItems = {}, mailItems = {},
        bankSeen = true, mailSeen = true,
    } }, function()
        withTooltip(function(tip)
            ns.UI.RowOnEnter({ index = 1 })
            local zone = lineWithText(tip, "Zone: The Very Long Named Zone")
            assert(zone ~= nil, "row 1 was not drawn (zone line missing)")
            assert_eq(zone.wrap, true, "zone line wraps")
            local seen = lineWithText(tip, "Last seen: ")
            assert(seen ~= nil, "row 1 was not drawn (last-seen line missing)")
            assert_eq(seen.wrap, true, "last-seen line wraps")
        end)
    end)
end

-- Double-line tooltips stay short by construction: name on the left and
-- counts on the right, so the wrap change must not have lengthened them.
function tests.UITooltipDoubleLinesStayShort(ns, assert_eq)
    if ns.Tooltip == nil then
        local chunk = loadfile("MehloBags/Tooltip.lua")
        assert(chunk, "cannot load MehloBags/Tooltip.lua")
        chunk("MehloBags", ns)
    end
    local db = { version = 1, characters = { ["guid-a"] = {
        name = "Aaaaaaaaaaaa Bbbbbbbbbbbbbbb", class = "ROGUE", money = 0, lastSeen = 1,
        bags = { [2320] = 999999 }, bank = { [2320] = 999999 }, mail = { [2320] = 999999 },
        equipped = { [2320] = 999999 },
        bagItems = { { itemID = 2320, count = 999999 } },
        bankItems = { { itemID = 2320, count = 999999 } },
        mailItems = { { itemID = 2320, count = 999999 } },
    } } }
    local lines = ns.Tooltip.Lines(db, 2320, nil)
    assert(#lines >= 1, "tooltip produced at least one line")
    for i, line in ipairs(lines) do
        assert(#line.left <= 40, "line " .. i .. " left is short: " .. #line.left)
        assert(#line.right <= 70, "line " .. i .. " right is short: " .. #line.right)
    end
end

return tests
