-- Tests for MehloGear/UI.lua and MehloGear/Tooltip.lua. The pure helpers
-- run directly; the frame build is exercised once with a permissive fake
-- frame, because the real build must be deferred until the first Toggle.
local shared = ...

-- MehloGear loads into its own namespace, never the shared one.
local ns = {}

-- Permissive fake frame: every field (a child like .Inset or a method) is
-- the fake itself, and calling it returns the fake, so frame:Method() and
-- frame.Child:Method() both work.
local fakeFrame
fakeFrame = setmetatable({}, {
    __index = function() return fakeFrame end,
    __call = function() return fakeFrame end,
})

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


function tests.AverageItemLevelCountsLikeTheCharacterSheet(_, assert_eq)
    assert_eq(UI.AverageItemLevel({ slots = {
        [1] = { itemLevel = 10 },
        [4] = { itemLevel = 1 },
        [19] = { itemLevel = 1 },
    } }), 10, "shirt and tabard leave the average alone")
    assert_eq(UI.AverageItemLevel({ slots = {
        [1] = { itemLevel = 10 },
        [16] = { itemLevel = 25, equipLoc = "INVTYPE_2HWEAPON" },
    } }), 20, "a two-hander with an empty off hand counts twice")
    assert_eq(UI.AverageItemLevel({ slots = {
        [16] = { itemLevel = 25, equipLoc = "INVTYPE_2HWEAPON" },
        [17] = { itemLevel = 15 },
    } }), 20, "a filled off hand counts once, so the two-hander does too")
end

function tests.EnchantIDReadsTheLinksSecondField(_, assert_eq)
    assert_eq(UI.EnchantID("|cff1eff00|Hitem:7000:1886::::::::15:::::|h[Helm]|h|r"), 1886, "enchanted")
    assert_eq(UI.EnchantID("|cff1eff00|Hitem:7000::::::::15:::::|h[Helm]|h|r"), nil, "empty field")
    assert_eq(UI.EnchantID("|cff1eff00|Hitem:7000:0::::::::15:::::|h[Helm]|h|r"), nil, "enchant 0")
    assert_eq(UI.EnchantID("[Old Helm]"), nil, "plain text is no item link")
    assert_eq(UI.EnchantID(nil), nil, "no link")
end

function tests.NeedsEnchantKnowsTheEnchantableSlots(_, assert_eq)
    assert_eq(UI.NeedsEnchant(1, "INVTYPE_HEAD"), true, "head")
    assert_eq(UI.NeedsEnchant(10, "INVTYPE_HAND"), true, "hands")
    assert_eq(UI.NeedsEnchant(2, "INVTYPE_NECK"), false, "neck")
    assert_eq(UI.NeedsEnchant(11, "INVTYPE_FINGER"), false, "ring")
    assert_eq(UI.NeedsEnchant(17, "INVTYPE_SHIELD"), true, "shield in the off hand")
    assert_eq(UI.NeedsEnchant(17, "INVTYPE_HOLDABLE"), false, "held in off hand")
    assert_eq(UI.NeedsEnchant(17, nil), false, "unknown off hand item")
end

function tests.SlotPositionFollowsTheCharacterSheet(_, assert_eq)
    local column, row = UI.SlotPosition(1)
    assert_eq(column, "left", "head on the left")
    assert_eq(row, 1, "at the top")
    column, row = UI.SlotPosition(9)
    assert_eq(column, "left", "wrist on the left")
    assert_eq(row, 8, "at the bottom of the column")
    column, row = UI.SlotPosition(10)
    assert_eq(column, "right", "hands on the right")
    assert_eq(row, 1, "at the top")
    column, row = UI.SlotPosition(17)
    assert_eq(column, "bottom", "off hand on the bottom row")
    assert_eq(row, 2, "in the middle")
    for slot = 1, 19 do
        assert_eq(UI.SlotPosition(slot) ~= nil, true, "slot " .. slot .. " has a place")
    end
end

function tests.SidebarHelpersMatchTheBagsColumn(_, assert_eq)
    local name, surname = UI.SidebarRowText({ name = "Mehlowyn", surname = "Plainstrider" })
    assert_eq(name, "Mehlowyn", "first name")
    assert_eq(surname, "Plainstrider", "surname")
    name, surname = UI.SidebarRowText({ name = "" })
    assert_eq(name, "Unknown", "empty name")
    assert_eq(surname, nil, "no surname")
    assert_eq(UI.SidebarRowOffset(3, 30), -60, "row 3 offset")
    assert_eq(UI.SidebarScrollFor(5, 30, 100, 0), 50, "row below the view")
    assert_eq(UI.SidebarScrollFor(2, 30, 100, 0), 0, "row in view")
    local frame = {}
    local points = { { "TOPLEFT", frame, "TOPLEFT", 4, -60 }, { "BOTTOMRIGHT", frame, "BOTTOMRIGHT", -6, 26 } }
    local inset = { points = points }
    function inset:GetNumPoints() return #self.points end
    function inset:GetPoint(index) return unpack(self.points[index]) end
    function inset:ClearAllPoints() self.points = {} end
    function inset:SetPoint(...) self.points[#self.points + 1] = { ... } end
    UI.ShiftLeftAnchors(inset, 170)
    assert_eq(inset.points[1][4], 174, "left edge moved right")
    assert_eq(inset.points[2][4], -6, "right edge kept")
end

function tests.ApplySlotOverlaysDrawsAndClearsMarks(_, assert_eq)
    local function region()
        local r = { shown = true }
        function r:SetPoint() end
        function r:SetSize() end
        function r:SetAtlas() end
        function r:SetTextColor() end
        function r:SetText(text) self.text = text end
        function r:SetShown(shown) self.shown = shown end
        return r
    end
    local button = {}
    function button:CreateFontString() return region() end
    function button:CreateTexture() return region() end
    UI.ApplySlotOverlays(button, { level = 18, missingEnchant = true })
    assert_eq(button.mehloLevel.text, "18", "item level printed")
    assert_eq(button.mehloEnchant.shown, true, "missing enchant marked")
    UI.ApplySlotOverlays(button, { level = 20, missingEnchant = false })
    assert_eq(button.mehloEnchant.shown, false, "enchanted item has no mark")
    UI.ApplySlotOverlays(button, nil)
    assert_eq(button.mehloLevel.text, "", "empty slot clears the level")
end

-- Runs after the Toggle test (names sort), so the frame already exists.
function tests.UIRefreshSelectsTheCurrentCharacterFirst(_, assert_eq)
    local saved = { UnitGUID = _G.UnitGUID, C_Item = _G.C_Item,
        SetItemButtonTexture = _G.SetItemButtonTexture }
    _G.UnitGUID = function() return "guid-b" end
    _G.C_Item = {
        GetItemInfoInstant = function(itemID) return itemID, nil, nil, nil, 134400 end,
        GetItemInfo = function() return nil end,
    }
    local drawn = 0
    _G.SetItemButtonTexture = function() drawn = drawn + 1 end
    ns.db = { version = 1, characters = {
        ["guid-a"] = { guid = "guid-a", name = "Rival", class = "MAGE",
            level = 0, lastSeen = 0, slots = {} },
        ["guid-b"] = { guid = "guid-b", name = "Sila", surname = "Dawnvale",
            class = "ROGUE", level = 40, lastSeen = 1,
            slots = { [1] = { itemID = 7000, link = "[Old Helm]", itemLevel = 10 } } },
    } }
    local ok, err = pcall(ns.UI.Refresh)
    for name, value in pairs(saved) do _G[name] = value end
    assert(ok, err)
    assert_eq(ns.UI.SelectedGuid(), "guid-b", "the current character is selected first")
    assert_eq(drawn, 19, "every slot of the sheet is drawn")
end

return tests
