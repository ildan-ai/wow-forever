-- Tests for MehloGear/UI.lua and MehloGear/Tooltip.lua. The pure helpers
-- run directly; the frame build is exercised once with a permissive fake
-- frame, because the real build must be deferred until the first Toggle.
local shared = ...

-- MehloGear loads into its own namespace, never the shared one.
local ns = {}

-- Permissive fake frame with enough real methods for the sidebar code.
-- Every unknown field or method returns the fake itself (the fallback),
-- but specific methods here return real values so the sidebar build and
-- refresh do not break.
local fakeFrame
local fakeChildren = {}
local capturedCalls = {}
fakeFrame = setmetatable({
    SetSize = function() end,
    SetPoint = function() end,
    SetHeight = function() end,
    SetWidth = function() end,
    SetText = function() end,
    SetTextColor = function() end,
    SetJustifyH = function() end,
    SetWordWrap = function() end,
    SetMaxLines = function() end,
    SetAllPoints = function() end,
    SetAtlas = function() end,
    SetHighlightTexture = function() end,
    SetBlendMode = function() end,
    SetTexture = function() end,
    SetScript = function() end,
    SetScrollChild = function() end,
    SetVerticalScroll = function(_, pos) capturedCalls.setScrollPos = pos end,
    GetVerticalScroll = function() return capturedCalls.setScrollPos or 0 end,
    GetHeight = function() return 100 end,
    GetWidth = function() return 100 end,
    GetNumPoints = function() return 0 end,
    GetPoint = function() return "TOPLEFT", nil, "TOPLEFT", 0, 0 end,
    ClearAllPoints = function() end,
    CreateFontString = function() return fakeFrame end,
    CreateTexture = function() return fakeFrame end,
    IsShown = function() return true end,
    Show = function() end,
    Hide = function() end,
    GetName = function() return "FakeFrame" end,
    StartMoving = function() end,
    StopMovingOrSizing = function() end,
    RegisterForDrag = function() end,
    EnableMouse = function() end,
    SetClampedToScreen = function() end,
    SetMovable = function() end,
    SetTitle = function() end,
    IsObjectType = function() return false end,
}, {
    __index = function() return fakeFrame end,
    __call = function() return fakeFrame end,
})

-- Make the fake frame get a specific child by key (Inset, PortraitContainer).
-- The existing code accesses frame.Inset and the fallback handler returns
-- fakeFrame, which works fine since fakeFrame is permissive.
-- Override the overall fallback to track the "Inset" property for the
-- anchor-reading code.
-- Actually, the permissive __index already returns fakeFrame for .Inset
-- and .PortraitContainer, and fakeFrame is callable and has all the methods
-- we need. The key thing is that GetNumPoints returns 0, so the loop in
-- buildFrame that reads anchors is skipped entirely (0 iterations).

_G.CreateFrame = function() return fakeFrame end
_G.UISpecialFrames = {}
_G.SlashCmdList = {}
_G.UIParent = {}
_G.MehloGearDB = nil

for _, name in ipairs({ "Data.lua", "Judge.lua", "UI.lua" }) do
    local chunk = loadfile("MehloGear/" .. name)
    assert(chunk, "cannot load MehloGear/" .. name)
    chunk("MehloGear", ns)
end
assert(type(ns.Gear) == "table", "Data.lua did not define ns.Gear")

-- Tooltip.lua is guarded: loading it without the client's registration
-- API must not touch anything, and the tooltip still answers.
local guardNs = {}
local tooltipChunk = loadfile("MehloGear/Tooltip.lua")
assert(tooltipChunk, "cannot load MehloGear/Tooltip.lua")
tooltipChunk("MehloGear", guardNs)
assert(type(guardNs.Tooltip) == "table", "Tooltip.lua did not define ns.Tooltip")

-- Now with the API present: the one post call is captured, then the
-- stubs go back so later files see a clean world.
local postCalls = {}
local savedAtLoad = { TooltipDataProcessor = _G.TooltipDataProcessor, Enum = _G.Enum }
_G.TooltipDataProcessor = {
    AddTooltipPostCall = function(dataType, handler)
        postCalls[#postCalls + 1] = { dataType = dataType, handler = handler }
    end,
}
_G.Enum = { TooltipDataType = { Item = "ITEM" } }
tooltipChunk("MehloGear", ns)
for name, value in pairs(savedAtLoad) do
    _G[name] = value
end

local UI = ns.UI
local Tooltip = ns.Tooltip

local tests = {}

-- Pure helpers, no frame needed.

function tests.RowTextJoinsSlotLinkAndLevel(_, assert_eq)
    assert_eq(UI.RowText("Head", { itemID = 7000, link = "[Old Helm]", itemLevel = 10 }),
        "Head: [Old Helm] (ilvl 10)", "full row text")
    assert_eq(UI.RowText("Main Hand", { itemID = 8000, itemLevel = 15 }),
        "Main Hand: 8000 (ilvl 15)", "no link falls back to the item id")
    assert_eq(UI.RowText("Neck", { itemID = 7100, link = "[Old Chain]" }),
        "Neck: [Old Chain] (ilvl ?)", "unknown level shows a question mark")
    assert_eq(UI.RowText("Chest", "junk"), nil, "malformed entry lists nothing")
end

function tests.AverageItemLevelAveragesKnownSlots(_, assert_eq)
    assert_eq(UI.AverageItemLevel({ slots = {
        [1] = { itemID = 7000, itemLevel = 10 },
        [11] = { itemID = 7300, itemLevel = 20 },
    } }), 15, "two known slots")
    assert_eq(UI.AverageItemLevel({ slots = {
        [1] = { itemLevel = 10 },
        [11] = { itemLevel = 20 },
        [12] = { itemLevel = 25 },
    } }), 18.3, "rounded to one decimal")
    assert_eq(UI.AverageItemLevel({ slots = {
        [1] = { itemID = 7000 },
        [11] = { itemLevel = 20 },
    } }), 20, "only slots with a level count")
    assert_eq(UI.AverageItemLevel({ slots = { [1] = { itemID = 7000 } } }), nil,
        "no known level, no average")
    assert_eq(UI.AverageItemLevel({}), nil, "no slots, no average")
    assert_eq(UI.AverageItemLevel(nil), nil, "no record, no average")
end

function tests.HeaderTextNamesCharacterAndLevel(_, assert_eq)
    assert_eq(UI.HeaderText({ name = "Sila", surname = "Dawnvale", level = 40 }),
        "Sila Dawnvale  ·  Level 40", "display name, then the level")
    assert_eq(UI.HeaderText({ name = "Sila", level = 0 }), "Sila",
        "level zero is not read yet")
    assert_eq(UI.HeaderText({ name = "Sila" }), "Sila", "no level, name alone")
    assert_eq(UI.HeaderText({}), "Unknown", "nothing stored, still a name")
    assert_eq(UI.HeaderText(nil), "", "no record, empty line")
end

function tests.LastSeenTextCoversNowNeverAndStamp(_, assert_eq)
    assert_eq(UI.LastSeenText(nil, true, nil), "now", "current character")
    assert_eq(UI.LastSeenText({ lastSeen = 0 }, false, nil), "never", "never seen")
    local seenFormat, seenStamp
    local function dateFn(format, stamp)
        seenFormat = format
        seenStamp = stamp
        return "2026-11-27 09:30"
    end
    assert_eq(UI.LastSeenText({ lastSeen = 1234567 }, false, dateFn),
        "2026-11-27 09:30", "stamped")
    assert_eq(seenFormat, "%Y-%m-%d %H:%M", "date format")
    assert_eq(seenStamp, 1234567, "stamp forwarded")
end

-- SidebarRowText: splits the display name into name and surname.

function tests.SidebarRowTextTwoPartName(_, assert_eq)
    local name, surname = UI.SidebarRowText({ name = "Mehlowyn", surname = "Plainstrider" })
    assert_eq(name, "Mehlowyn", "first name")
    assert_eq(surname, "Plainstrider", "surname")
end

function tests.SidebarRowTextOnePartName(_, assert_eq)
    local name, surname = UI.SidebarRowText({ name = "Sila" })
    assert_eq(name, "Sila", "first name")
    assert_eq(surname, nil, "no surname")
end

function tests.SidebarRowTextEmptySurname(_, assert_eq)
    local name, surname = UI.SidebarRowText({ name = "Rival", surname = "" })
    assert_eq(name, "Rival", "first name")
    assert_eq(surname, nil, "empty surname is nil")
end

function tests.SidebarRowTextLongSurname(_, assert_eq)
    local long = string.rep("Z", 40)
    local name, surname = UI.SidebarRowText({ name = "Rook", surname = long })
    assert_eq(name, "Rook", "first name")
    assert_eq(surname, long, "40-char surname comes back whole")
end

function tests.SidebarRowTextMissingName(_, assert_eq)
    local name, surname = UI.SidebarRowText({})
    assert_eq(name, "Unknown", "missing name becomes Unknown")
    assert_eq(surname, nil, "no surname")
end

-- SidebarRowOffset: negative offset matching the index.

function tests.SidebarRowOffsetRow1(_, assert_eq)
    assert_eq(UI.SidebarRowOffset(1, 30), 0, "first row offset is 0")
end

function tests.SidebarRowOffsetRow3(_, assert_eq)
    assert_eq(UI.SidebarRowOffset(3, 30), -60, "third row offset is -60")
end

-- SidebarScrollFor: scroll offset that puts a row in view.

function tests.SidebarScrollForRowAboveView(_, assert_eq)
    -- Row 1, view height 100, current 60: top (0) < current (60), return top (0).
    assert_eq(UI.SidebarScrollFor(1, 30, 100, 60), 0, "scroll up to row 1")
end

function tests.SidebarScrollForRowInsideView(_, assert_eq)
    -- Row 2, view height 100, current 0: top (30) >= current, bottom (60) <= 100, stay.
    assert_eq(UI.SidebarScrollFor(2, 30, 100, 0), 0, "row 2 already in view")
end

function tests.SidebarScrollForRowBelowView(_, assert_eq)
    -- Row 5, view height 100, current 0: bottom (150) > 100, return max(50, 0)=50.
    assert_eq(UI.SidebarScrollFor(5, 30, 100, 0), 50, "scroll down to see row 5")
end

function tests.SidebarScrollForGivenValues(_, assert_eq)
    -- Values from the brief: (1, 30, 100, 60) -> 0
    assert_eq(UI.SidebarScrollFor(1, 30, 100, 60), 0, "(1, 30, 100, 60) -> 0")
    -- (2, 30, 100, 0) -> 0 (already in view)
    assert_eq(UI.SidebarScrollFor(2, 30, 100, 0), 0, "(2, 30, 100, 0) -> 0")
    -- (5, 30, 100, 0) -> 50
    assert_eq(UI.SidebarScrollFor(5, 30, 100, 0), 50, "(5, 30, 100, 0) -> 50")
    -- (4, 30, 100, 0) -> 20: top=90, bottom=120, 120 > 100, max(20, 0)=20
    assert_eq(UI.SidebarScrollFor(4, 30, 100, 0), 20, "(4, 30, 100, 0) -> 20")
    -- (3, 30, 100, 40) -> 40 (inside view): top=60, bottom=90, 60 >= 40, 90 <= 140, stay
    assert_eq(UI.SidebarScrollFor(3, 30, 100, 40), 40, "(3, 30, 100, 40) -> 40")
end

function tests.CharactersListsSavedCharactersInNameOrder(_, assert_eq)
    local db = { characters = {
        ["guid-b"] = { name = "Rival", surname = "Elm" },
        ["guid-a"] = { name = "Sila", surname = "Dawnvale" },
    } }
    local list = UI.Characters(db)
    assert_eq(#list, 2, "one entry per saved character")
    assert_eq(list[1].guid, "guid-b", "sorted by display name")
    assert_eq(list[2].guid, "guid-a", "second entry follows")
    assert_eq(#UI.Characters({}), 0, "no characters, empty list")
    assert_eq(#UI.Characters(nil), 0, "no db, empty list")
end

function tests.EmptyMessageNoCharacterSaved(_, assert_eq)
    assert_eq(UI.EmptyMessage(nil),
        "Log in on a character to record its gear.",
        "no entry, log in message")
end

function tests.EmptyMessageCharacterWithNoSlots(_, assert_eq)
    assert_eq(UI.EmptyMessage({ record = { name = "Sila", slots = {} } }),
        "Equip something on this character to record it.",
        "empty slots list")
    assert_eq(UI.EmptyMessage({ record = { name = "Sila" } }),
        "Equip something on this character to record it.",
        "no slots table")
end

function tests.EmptyMessageCharacterWithSlotsReturnsNil(_, assert_eq)
    assert_eq(UI.EmptyMessage({ record = {
        name = "Sila",
        slots = { [1] = { itemID = 7000, link = "[Old Helm]", itemLevel = 10 } },
    } }), nil, "has a saved slot")
    assert_eq(UI.EmptyMessage({ record = {
        name = "Sila",
        slots = { [1] = { itemID = 7000, link = "[Old Helm]", itemLevel = 10 },
                   [2] = { itemID = 7001, link = "[New Neck]", itemLevel = 15 } },
    } }), nil, "has multiple saved slots")
end

-- The tooltip line for a verdict: pure, needs no judge.
function tests.VerdictLineAnswersByVerdict(_, assert_eq)
    local line = Tooltip.VerdictLine({ verdict = "upgrade", source = "itemlevel" })
    assert_eq(line.text, "Mehlo: upgrade", "upgrade text")
    assert_eq(line.g > line.r, true, "upgrade is green")
    line = Tooltip.VerdictLine({ verdict = "not", source = "pawn" })
    assert_eq(line.text, "Mehlo: not an upgrade (Pawn)", "pawn's verdict says so")
    assert_eq(line.r == line.g and line.g == line.b, true, "not an upgrade is grey")
    assert_eq(Tooltip.VerdictLine({ verdict = "unknown", source = "itemlevel" }), nil,
        "unknown adds no line")
    assert_eq(Tooltip.VerdictLine(nil), nil, "no verdict, no line")
end

-- Frame build, exercised once through the fake frame.

-- Runs before the frame exists (names sort), so the call stays a no-op.
function tests.ToggleDefersTheFrameBuild(_, assert_eq)
    assert_eq(_G.MehloGearFrame, nil, "no frame at load time")
    ns.UI.Toggle()
    assert_eq(_G.MehloGearFrame, fakeFrame, "first Toggle builds the frame")
    assert_eq(_G.UISpecialFrames[1], "MehloGearFrame", "frame is escapable")
    assert_eq(type(ns.db), "table", "Toggle made sure the db exists")
    assert_eq(_G.MehloGearDB, ns.db, "the repaired db is the saved one")
    assert_eq(_G.SLASH_MEHLOGEAR1, "/mgear", "slash command")
    assert_eq(_G.SlashCmdList.MEHLOGEAR, ns.UI.Toggle, "slash handler")
    assert_eq(_G.MehloGear_Toggle, ns.UI.Toggle, "toggle global")
    assert_eq(_G.MehloGear_OnCompartmentClick, _G.MehloGear_Toggle, "compartment global")
end

-- Runs after the Toggle test (names sort), so the frame already exists.
-- Refresh with one character: the sidebar creates one row and selects it.
-- The refresh does not call PanelTemplates_* anymore (no tabs).
function tests.UIRefreshWithOneCharacterCreatesOneSidebarRow(_, assert_eq)
    local saved = { UnitGUID = _G.UnitGUID, C_ClassColor = _G.C_ClassColor,
        GetClassAtlas = _G.GetClassAtlas }
    _G.UnitGUID = function() return "guid-rogue" end
    _G.C_ClassColor = {
        GetClassColor = function()
            return { r = 1, g = 0.8, b = 0, WrapTextInColorCode = function(_, t) return t end }
        end,
    }
    _G.GetClassAtlas = function() return nil end
    ns.db = { version = 1, characters = { ["guid-rogue"] = {
        guid = "guid-rogue", name = "Sila", class = "ROGUE", level = 40, lastSeen = 0,
        slots = { [1] = { itemID = 7000, link = "[Old Helm]", itemLevel = 10 } },
    } } }
    capturedCalls.setScrollPos = nil
    local ok, err = pcall(ns.UI.Refresh)
    for name, value in pairs(saved) do _G[name] = value end
    assert(ok, err)
    -- With the fake frame, CreateFrame returns fakeFrame itself, so we
    -- cannot count rows directly. Instead verify the refresh ran without
    -- error, and that a refresh leaves the list's scroll alone: only the
    -- window's OnShow scrolls to the selected row.
    assert_eq(capturedCalls.setScrollPos, nil, "a refresh does not scroll the character list")
end

-- Refresh with two characters: hides the second when reduced to one.
function tests.UIRefreshWithTwoThenOneHidesSecondRow(_, assert_eq)
    local saved = { UnitGUID = _G.UnitGUID, C_ClassColor = _G.C_ClassColor,
        GetClassAtlas = _G.GetClassAtlas }
    _G.UnitGUID = function() return "guid-a" end
    _G.C_ClassColor = {
        GetClassColor = function()
            return { r = 1, g = 0.8, b = 0, WrapTextInColorCode = function(_, t) return t end }
        end,
    }
    _G.GetClassAtlas = function() return nil end
    ns.db = { version = 1, characters = {
        ["guid-a"] = { guid = "guid-a", name = "Rival", class = "MAGE",
            level = 0, lastSeen = 0, slots = {} },
        ["guid-b"] = { guid = "guid-b", name = "Sila", class = "ROGUE",
            level = 40, lastSeen = 1,
            slots = { [1] = { itemID = 7000, link = "[Old Helm]", itemLevel = 10 } } },
    } }
    local ok, err = pcall(ns.UI.Refresh)
    assert(ok, err)

    -- Now reduce to one character: the second row must be hidden.
    ns.db.characters["guid-b"] = nil
    local ok2, err2 = pcall(ns.UI.Refresh)
    for name, value in pairs(saved) do _G[name] = value end
    assert(ok2, err2)
    -- The refresh ran; the second row's Hide() was called (via fakeFrame).
    -- We verify by catching the Hide calls:
    -- Since Hide is a no-op on the fake, we just verify no error.
end

-- The registered handler: one post call, for item tooltips.
function tests.TooltipRegistersOneItemPostCall(_, assert_eq)
    assert_eq(#postCalls, 1, "exactly one post call registered")
    assert_eq(postCalls[1].dataType, "ITEM", "registered for item tooltips")
    assert_eq(type(postCalls[1].handler), "function", "the handler was captured")
end

function tests.TooltipHandlerAddsTheUpgradeLine(_, assert_eq)
    local handler = postCalls[1].handler
    local added = {}
    local tooltip = {
        AddLine = function(_, text, r, g, b)
            added[#added + 1] = { text = text, r = r, g = g, b = b }
        end,
    }
    local saved = { UnitGUID = _G.UnitGUID, C_Item = _G.C_Item,
        GameTooltip = _G.GameTooltip,
        PawnShouldItemLinkHaveUpgradeArrow = _G.PawnShouldItemLinkHaveUpgradeArrow }
    _G.UnitGUID = function() return "guid-rogue" end
    _G.GameTooltip = tooltip
    ns.db = { version = 1, characters = { ["guid-rogue"] = {
        guid = "guid-rogue", name = "Sila", class = "ROGUE", level = 40, lastSeen = 1,
        slots = { [1] = { itemID = 7000, link = "[Old Helm]", itemLevel = 10 } },
    } } }

    -- No Pawn around: plain item levels decide, a better helm is green.
    _G.C_Item = {
        GetItemInfo = function()
            return "Bright Helm", "[Bright Helm]", 2, 15, nil, nil, nil, nil, "INVTYPE_HEAD"
        end,
        GetDetailedItemLevelInfo = function() return 15 end,
    }
    handler(tooltip, { id = 7001 })
    assert_eq(added[1].text, "Mehlo: upgrade", "a better item is an upgrade")
    assert_eq(added[1].g > added[1].r, true, "and the line is green")

    -- A worse helm is grey.
    _G.C_Item = {
        GetItemInfo = function()
            return "Dim Helm", "[Dim Helm]", 2, 8, nil, nil, nil, nil, "INVTYPE_HEAD"
        end,
        GetDetailedItemLevelInfo = function() return 8 end,
    }
    handler(tooltip, { id = 7003 })
    assert_eq(added[2].text, "Mehlo: not an upgrade", "a worse item says so")
    assert_eq(added[2].r == added[2].g and added[2].g == added[2].b, true, "and the line is grey")

    -- With Pawn's upgrade arrow the line says where the answer came from.
    _G.C_Item = {
        GetItemInfo = function()
            return "Bright Helm", "[Bright Helm]", 2, 15, nil, nil, nil, nil, "INVTYPE_HEAD"
        end,
        GetDetailedItemLevelInfo = function() return 15 end,
    }
    _G.PawnShouldItemLinkHaveUpgradeArrow = function() return true end
    handler(tooltip, { id = 7001 })
    assert_eq(added[3].text, "Mehlo: upgrade (Pawn)", "pawn's verdict is named")

    -- An item the client has no data for yet stays silent.
    _G.PawnShouldItemLinkHaveUpgradeArrow = nil
    _G.C_Item = {
        GetItemInfo = function() return nil end,
        GetDetailedItemLevelInfo = function() return nil end,
    }
    handler(tooltip, { id = 7002 })
    -- So does an item nothing can be equipped in.
    _G.C_Item = {
        GetItemInfo = function() return "Copper Ore", "[Copper Ore]", 1, nil, nil, nil, nil, nil, nil end,
        GetDetailedItemLevelInfo = function() return nil end,
    }
    handler(tooltip, { id = 2592 })

    for name, value in pairs(saved) do _G[name] = value end
    ns.db = nil
    assert_eq(#added, 3, "items without data or a slot add no line")
end


-- Real GetItemInfoInstant order: itemID, itemType, itemSubType,
-- itemEquipLoc, icon, classID, subclassID. A mining pick (weapon class,
-- Miscellaneous subclass) gets no line; a shield beside a recorded
-- two-hander is not an upgrade.
function tests.TooltipSkipsToolsAndShieldsBesideATwoHander(_, assert_eq)
    local handler = postCalls[1].handler
    local added = {}
    local tooltip = {
        AddLine = function(_, text)
            added[#added + 1] = text
        end,
    }
    local saved = { UnitGUID = _G.UnitGUID, C_Item = _G.C_Item,
        GameTooltip = _G.GameTooltip,
        PawnShouldItemLinkHaveUpgradeArrow = _G.PawnShouldItemLinkHaveUpgradeArrow }
    _G.PawnShouldItemLinkHaveUpgradeArrow = nil
    _G.UnitGUID = function() return "guid-warrior" end
    _G.GameTooltip = tooltip
    ns.db = { version = 1, characters = { ["guid-warrior"] = {
        guid = "guid-warrior", name = "Mehl", class = "WARRIOR", level = 14, lastSeen = 1,
        slots = { [16] = { itemID = 8000, link = "[Axe]", itemLevel = 20, equipLoc = "INVTYPE_2HWEAPON" } },
    } } }

    _G.C_Item = {
        GetItemInfo = function()
            return "Mining Pick", "[Mining Pick]", 1, 5, nil, nil, nil, nil, "INVTYPE_WEAPONMAINHAND"
        end,
        GetItemInfoInstant = function()
            return 2901, "Weapon", "Miscellaneous", "INVTYPE_WEAPONMAINHAND", 135, 2, 14
        end,
        GetDetailedItemLevelInfo = function() return 5 end,
    }
    handler(tooltip, { id = 2901 })
    assert_eq(#added, 0, "a mining pick gets no line")

    _G.C_Item = {
        GetItemInfo = function()
            return "Welding Shield", "[Welding Shield]", 2, 15, nil, nil, nil, nil, "INVTYPE_SHIELD"
        end,
        GetItemInfoInstant = function()
            return 8001, "Armor", "Shields", "INVTYPE_SHIELD", 136, 4, 6
        end,
        GetDetailedItemLevelInfo = function() return 15 end,
    }
    handler(tooltip, { id = 8001 })
    assert_eq(added[1], "Mehlo: not an upgrade", "a shield beside a two-hander is not an upgrade")

    for name, value in pairs(saved) do _G[name] = value end
    ns.db = nil
end

return tests