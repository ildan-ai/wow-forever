-- Tests for MehloGear/UI.lua and MehloGear/Tooltip.lua. The pure helpers
-- run directly; the frame build is exercised once with a permissive fake
-- frame, because the real build must be deferred until the first Toggle.
local shared = ...
local F = loadfile("tests/mehlogear_fixture.lua")()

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

for _, name in ipairs({ "Data.lua", "Weights.lua", "Judge.lua", "Sheet.lua", "UI.lua" }) do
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
        "Sila Dawnvale  \194\183  Level 40", "display name, then the level")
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
    -- Upgrade with medium confidence.
    local line = Tooltip.VerdictLine({ verdict = "upgrade", confidence = "medium", reason = "x" })
    assert_eq(line.text, "Mehlo: upgrade (medium confidence)", "upgrade medium text")
    assert_eq(line.detail, "x", "upgrade medium detail")
    assert_eq(line.g > line.r, true, "upgrade is green")

    -- Not an upgrade with high confidence.
    line = Tooltip.VerdictLine({ verdict = "not", confidence = "high" })
    assert_eq(line.text, "Mehlo: not an upgrade (high confidence)", "not high text")
    assert_eq(line.r == line.g and line.g == line.b, true, "not an upgrade is grey")

    -- Verdict without confidence: no detail.
    line = Tooltip.VerdictLine({ verdict = "upgrade" })
    assert_eq(line.text, "Mehlo: upgrade", "no confidence text")
    assert_eq(line.detail, nil, "no confidence detail nil")

    -- unknown adds no line.
    assert_eq(Tooltip.VerdictLine({ verdict = "unknown" }), nil,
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

-- Small helper that sets a class as verified, and also swaps in the
-- frozen mechanics rows from the shared fixture so Row(class, spec,
-- level) returns F.LEGACY[class][spec] for spec 1..3 (falling back to
-- default), or nil for an unknown class. Both the verified flag and the
-- original Row are restored, and any error is rethrown.
local function withVerified(classToken, fn)
    local entry = ns.Gear.Weights.CLASSES[classToken]
    local saved = entry and entry.verified
    if entry then
        entry.verified = true
    end
    local savedRow = ns.Gear.Weights.Row
    ns.Gear.Weights.Row = function(class, spec, level)
        local rows = F.LEGACY[class]
        if not rows then
            return nil
        end
        if type(spec) == "number" and math.floor(spec) == spec and spec >= 1 and spec <= 3 and rows[spec] then
            return rows[spec]
        end
        return rows.default
    end
    local ok, err = pcall(fn)
    if entry then
        entry.verified = saved
    end
    ns.Gear.Weights.Row = savedRow
    if not ok then
        error(err, 2)
    end
end

-- Build a fake C_Item table where lookups work by both id and link.
-- GetItemInfo returns the 16 return values; GetItemInfoInstant returns
-- itemID, "Armor", "Leather", equipLoc, 0, classID, subclassID;
-- GetItemStats returns the stats table or nil; GetItemSpell returns nil.
local function fakeClient(items)
    -- Build a lookup that maps both ids and links to the same spec.
    local lookup = {}
    for key, spec in pairs(items) do
        local keyStr = type(key) == "string" and key or tostring(key)
        lookup[keyStr] = spec
        if spec.info and spec.info.link then
            lookup[spec.info.link] = spec
        end
    end
    local client = {}
    function client.GetItemInfo(linkOrId)
        local key = type(linkOrId) == "string" and linkOrId or tostring(linkOrId)
        local spec = lookup[key]
        if spec == nil then
            return nil
        end
        local info = spec.info
        if info == nil then
            return nil
        end
        return info.name, info.link, info.quality, info.itemLevel, info.minLevel,
            "Armor", "Leather", 1, info.equipLoc, 0, 0, info.classID, info.subclassID, 0, 0, nil
    end
    function client.GetItemInfoInstant(linkOrId)
        local key = type(linkOrId) == "string" and linkOrId or tostring(linkOrId)
        local spec = lookup[key]
        if spec == nil then
            return nil
        end
        local info = spec.info
        if info == nil then
            return nil
        end
        return info.link or key, "Armor", "Leather", info.equipLoc, 0, info.classID, info.subclassID
    end
    function client.GetItemStats(link)
        local key = type(link) == "string" and link or tostring(link)
        local spec = lookup[key]
        if spec == nil then
            return nil
        end
        return spec.stats
    end
    function client.GetItemSpell(link)
        return nil
    end
    return client
end

local function recordFor(guid, class, level, slots)
    return {
        guid = guid, name = "Tester", class = class, level = level, lastSeen = 1,
        slots = slots or {},
    }
end

-- Save and restore _G entries around a test call.
local function wrapAndSave(globals, fn)
    local saved = {}
    for name in pairs(globals) do
        saved[name] = _G[name]
    end
    local ok, err = pcall(fn)
    for name, _ in pairs(globals) do
        _G[name] = saved[name]
    end
    if not ok then
        error(err, 2)
    end
end

-- Build a C_TooltipInfo from items keyed by link or id.  Iterates
-- pairs(items) to find the spec whose info.link matches, because keys
-- may be either link strings or numeric ids.  Returns nil when no spec
-- matches.  The lines table includes the item name, then one line per
-- stat in sorted key order: ITEM_MOD_AGILITY_SHORT -> "+v Agility",
-- ITEM_MOD_STAMINA_SHORT -> "+v Stamina",
-- ITEM_MOD_STRENGTH_SHORT -> "+v Strength",
-- ITEM_MOD_INTELLECT_SHORT -> "+v Intellect",
-- ITEM_MOD_SPIRIT_SHORT -> "+v Spirit",
-- RESISTANCE0_NAME -> "v Armor",
-- any other key adds no line.
local function tooltipInfoFor(items)
    return {
        GetHyperlink = function(link)
            local spec
            for _, s in pairs(items) do
                if type(s) == "table" and type(s.info) == "table" and s.info.link == link then
                    spec = s
                    break
                end
            end
            if spec == nil or spec.stats == nil then
                return nil
            end
            local lines = {}
            lines[#lines + 1] = { leftText = spec.info.name }
            -- Collect keys and sort them for consistent order.
            local keys = {}
            for k in pairs(spec.stats) do
                keys[#keys + 1] = k
            end
            table.sort(keys)
            for _, k in ipairs(keys) do
                local v = spec.stats[k]
                if k == "ITEM_MOD_AGILITY_SHORT" then
                    lines[#lines + 1] = { leftText = "+" .. v .. " Agility" }
                elseif k == "ITEM_MOD_STAMINA_SHORT" then
                    lines[#lines + 1] = { leftText = "+" .. v .. " Stamina" }
                elseif k == "ITEM_MOD_STRENGTH_SHORT" then
                    lines[#lines + 1] = { leftText = "+" .. v .. " Strength" }
                elseif k == "ITEM_MOD_INTELLECT_SHORT" then
                    lines[#lines + 1] = { leftText = "+" .. v .. " Intellect" }
                elseif k == "ITEM_MOD_SPIRIT_SHORT" then
                    lines[#lines + 1] = { leftText = "+" .. v .. " Spirit" }
                elseif k == "RESISTANCE0_NAME" then
                    lines[#lines + 1] = { leftText = v .. " Armor" }
                end
                -- Any other key adds no line.
            end
            return { lines = lines }
        end,
    }
end

function tests.TooltipHandlerAddsTheUpgradeLine(_, assert_eq)
    local handler = postCalls[1].handler
    local added = {}
    local tooltip = {
        AddLine = function(_, text, r, g, b)
            added[#added + 1] = { text = text, r = r, g = g, b = b }
        end,
    }
    local restoreG = {
        UnitGUID = true, C_Item = true, GameTooltip = true, C_TooltipInfo = true,
        ITEM_SPELL_TRIGGER_ONEQUIP = true, ITEM_SPELL_TRIGGER_ONUSE = true,
        ITEM_SPELL_TRIGGER_ONPROC = true, ITEM_MOD_AGILITY = true,
        ITEM_MOD_STAMINA = true, ITEM_MOD_STRENGTH = true,
        ITEM_MOD_INTELLECT = true, ITEM_MOD_SPIRIT = true,
    }
    wrapAndSave(restoreG, function()
        _G.UnitGUID = function() return "guid-rogue" end
        _G.GameTooltip = tooltip
        _G.ITEM_SPELL_TRIGGER_ONEQUIP = "Equip:"
        _G.ITEM_SPELL_TRIGGER_ONUSE = "Use:"
        _G.ITEM_SPELL_TRIGGER_ONPROC = "Chance on hit:"
        _G.ITEM_MOD_AGILITY = "%c%d Agility"
        _G.ITEM_MOD_STAMINA = "%c%d Stamina"
        _G.ITEM_MOD_STRENGTH = "%c%d Strength"
        _G.ITEM_MOD_INTELLECT = "%c%d Intellect"
        _G.ITEM_MOD_SPIRIT = "%c%d Spirit"
        ns.db = { version = 1, characters = { ["guid-rogue"] = recordFor("guid-rogue", "ROGUE", 40, {
            [1] = { itemID = 7000, link = "[Old Helm]", itemLevel = 10, equipLoc = "INVTYPE_HEAD" },
        }) } }

        -- Worn [Old Helm] with AGI=3, ARMOR=20 scores 4.6 for a rogue (agi*1.4 + armor*0.02).
        -- Hovered [Bright Helm] with AGI=8, ARMOR=20 scores 11.6 (upgrade, +152%).
        -- Hovered with AGI=1, ARMOR=20 scores 1.8 (not an upgrade, 61% lower).
        local items = {
            ["[Old Helm]"] = {
                info = { name = "Old Helm", link = "[Old Helm]", quality = 2, itemLevel = 10, minLevel = nil, equipLoc = "INVTYPE_HEAD", classID = 4, subclassID = 2 },
                stats = { ITEM_MOD_AGILITY_SHORT = 3, RESISTANCE0_NAME = 20 },
            },
            [7001] = {
                info = { name = "Bright Helm", link = "[Bright Helm]", quality = 2, itemLevel = 15, minLevel = nil, equipLoc = "INVTYPE_HEAD", classID = 4, subclassID = 2 },
                stats = { ITEM_MOD_AGILITY_SHORT = 8, RESISTANCE0_NAME = 20 },
            },
        }
        _G.C_TooltipInfo = tooltipInfoFor(items)

        withVerified("ROGUE", function()
            -- A better helm: AGILITY 8, ARMOR 20 -> upgrade green.
            _G.C_Item = fakeClient(items)
            handler(tooltip, { id = 7001, hyperlink = "[Bright Helm]" })
            local foundMehlo = string.find(added[1].text or "", "Mehlo: upgrade", 1, true)
            assert_eq(foundMehlo ~= nil, true,
                "a better helm line starts with Mehlo: upgrade, got "
                .. tostring(added[1].text))
            assert_eq(added[1].g > added[1].r, true, "and the line is green")
            -- A second detail line follows, grey.
            assert_eq(#added >= 2, true, "at least two lines added for upgrade")
            assert_eq(type(added[2]), "table", "second line is a table")
            assert_eq(added[2].g, 0.6,
                "detail line grey channel is 0.6, got " .. tostring(added[2].g))

            -- A worse helm: AGILITY 1, ARMOR 20 -> "not" grey.
            items[7001].stats = { ITEM_MOD_AGILITY_SHORT = 1, RESISTANCE0_NAME = 20 }
            handler(tooltip, { id = 7001, hyperlink = "[Bright Helm]" })
            local foundNot = string.find(added[3].text or "", "Mehlo: not an upgrade", 1, true)
            assert_eq(foundNot ~= nil, true,
                "a worse helm line starts with Mehlo: not an upgrade, got "
                .. tostring(added[3].text))
            assert_eq(added[3].r == added[3].g and added[3].g == added[3].b, true,
                "and the line is grey")

            -- An item whose stats are not loaded (GetItemStats returns nil) adds nothing.
            items[7001].stats = nil
            handler(tooltip, { id = 7001, hyperlink = "[Bright Helm]" })
        end)

        -- An item with no equipLoc adds nothing.
        local noItems = {
            [2592] = {
                info = { name = "Copper Ore", link = "[Copper Ore]", quality = 1, itemLevel = nil, minLevel = nil, equipLoc = nil, classID = 0, subclassID = 0 },
                stats = nil,
            },
        }
        _G.C_Item = fakeClient(noItems)
        handler(tooltip, { id = 2592, hyperlink = "[Copper Ore]" })

        -- With the class NOT verified (the shipped state) nothing is added.
        _G.C_Item = fakeClient({
            ["[Old Helm]"] = {
                info = { name = "Old Helm", link = "[Old Helm]", quality = 2, itemLevel = 10, minLevel = nil, equipLoc = "INVTYPE_HEAD", classID = 4, subclassID = 2 },
                stats = { ITEM_MOD_AGILITY_SHORT = 3, RESISTANCE0_NAME = 20 },
            },
            [7001] = {
                info = { name = "Bright Helm", link = "[Bright Helm]", quality = 2, itemLevel = 15, minLevel = nil, equipLoc = "INVTYPE_HEAD", classID = 4, subclassID = 2 },
                stats = { ITEM_MOD_AGILITY_SHORT = 8, RESISTANCE0_NAME = 20 },
            },
        })
        handler(tooltip, { id = 7001, hyperlink = "[Bright Helm]" })
    end)
    ns.db = nil
    assert_eq(#added, 4, "two verdict items each add two lines")
end

function tests.TooltipNamesTheLevelForItemsAboveTheCharacterLevel(_, assert_eq)
    local handler = postCalls[1].handler
    local added = {}
    local tooltip = {
        AddLine = function(_, text, r, g, b)
            added[#added + 1] = { text = text, r = r, g = g, b = b }
        end,
    }
    local restoreG = {
        UnitGUID = true, C_Item = true, GameTooltip = true, C_TooltipInfo = true,
        ITEM_SPELL_TRIGGER_ONEQUIP = true, ITEM_SPELL_TRIGGER_ONUSE = true,
        ITEM_SPELL_TRIGGER_ONPROC = true, ITEM_MOD_AGILITY = true,
        ITEM_MOD_STAMINA = true, ITEM_MOD_STRENGTH = true,
        ITEM_MOD_INTELLECT = true, ITEM_MOD_SPIRIT = true,
    }
    wrapAndSave(restoreG, function()
        _G.UnitGUID = function() return "guid-rogue" end
        _G.GameTooltip = tooltip
        _G.ITEM_SPELL_TRIGGER_ONEQUIP = "Equip:"
        _G.ITEM_SPELL_TRIGGER_ONUSE = "Use:"
        _G.ITEM_SPELL_TRIGGER_ONPROC = "Chance on hit:"
        _G.ITEM_MOD_AGILITY = "%c%d Agility"
        _G.ITEM_MOD_STAMINA = "%c%d Stamina"
        _G.ITEM_MOD_STRENGTH = "%c%d Strength"
        _G.ITEM_MOD_INTELLECT = "%c%d Intellect"
        _G.ITEM_MOD_SPIRIT = "%c%d Spirit"
        ns.db = { version = 1, characters = { ["guid-rogue"] = recordFor("guid-rogue", "ROGUE", 40, {
            [1] = { itemID = 7000, link = "[Old Helm]", itemLevel = 10, equipLoc = "INVTYPE_HEAD" },
        }) } }

        -- Worn [Old Helm] with AGI=3, ARMOR=20 scores 4.6 for a rogue (agi*1.4 + armor*0.02).
        -- Hovered [Bright Helm] with AGI=8, ARMOR=20 scores 11.6 (upgrade).
        local items = {
            ["[Old Helm]"] = {
                info = { name = "Old Helm", link = "[Old Helm]", quality = 2, itemLevel = 10, minLevel = nil, equipLoc = "INVTYPE_HEAD", classID = 4, subclassID = 2 },
                stats = { ITEM_MOD_AGILITY_SHORT = 3, RESISTANCE0_NAME = 20 },
            },
            [7001] = {
                info = { name = "Bright Helm", link = "[Bright Helm]", quality = 2, itemLevel = 15, minLevel = 41, equipLoc = "INVTYPE_HEAD", classID = 4, subclassID = 2 },
                stats = { ITEM_MOD_AGILITY_SHORT = 8, RESISTANCE0_NAME = 20 },
            },
        }
        _G.C_TooltipInfo = tooltipInfoFor(items)

        withVerified("ROGUE", function()
            -- minLevel 41 > level 40: the line names the level.
            _G.C_Item = fakeClient(items)
            handler(tooltip, { id = 7001, hyperlink = "[Bright Helm]" })
            assert_eq(#added, 1, "an item above the character level adds one line")
            assert_eq(added[1].text, "Mehlo: upgrade at level 41",
                "the line names the level")
            assert_eq(added[1].r, 0, "the line is green (red channel is 0)")
            assert_eq(added[1].g, 0.8, "the line's green channel is 0.8")
            assert_eq(added[1].b, 0, "the line is green (blue channel is 0)")

            -- minLevel 40, same as character level: line appears.
            items[7001].info.minLevel = 40
            handler(tooltip, { id = 7001, hyperlink = "[Bright Helm]" })
            local found1 = string.find(added[2].text or "", "Mehlo: upgrade", 1, true)
            assert_eq(found1 ~= nil, true,
                "an item at the character level starts with Mehlo: upgrade, got "
                .. tostring(added[2].text))

            -- nil minLevel: line appears.
            items[7001].info.minLevel = nil
            handler(tooltip, { id = 7001, hyperlink = "[Bright Helm]" })
            local found2 = string.find(added[4].text or "", "Mehlo: upgrade", 1, true)
            assert_eq(found2 ~= nil, true,
                "an item with no required level starts with Mehlo: upgrade, got "
                .. tostring(added[4].text))
        end)
    end)
    ns.db = nil
end

function tests.TooltipSkipsToolsAndShieldsBesideATwoHander(_, assert_eq)
    local handler = postCalls[1].handler
    local added = {}
    local tooltip = {
        AddLine = function(_, text)
            added[#added + 1] = text
        end,
    }
    local restoreG = {
        UnitGUID = true, C_Item = true, GameTooltip = true, C_TooltipInfo = true,
    }
    wrapAndSave(restoreG, function()
        _G.UnitGUID = function() return "guid-warrior" end
        _G.GameTooltip = tooltip
        _G.C_TooltipInfo = nil
        ns.db = { version = 1, characters = { ["guid-warrior"] = recordFor("guid-warrior", "WARRIOR", 14, {
            [16] = { itemID = 8000, link = "[Axe]", itemLevel = 20, equipLoc = "INVTYPE_2HWEAPON" },
        }) } }

        withVerified("WARRIOR", function()
            -- Mining pick (classID 2, subclassID 14, INVTYPE_WEAPONMAINHAND) adds nothing.
            local pickItems = {
                [2901] = {
                    info = { name = "Mining Pick", link = "[Mining Pick]", quality = 1, itemLevel = 5, minLevel = nil, equipLoc = "INVTYPE_WEAPONMAINHAND", classID = 2, subclassID = 14 },
                    stats = { ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 5 },
                },
            }
            _G.C_Item = fakeClient(pickItems)
            handler(tooltip, { id = 2901, hyperlink = "[Mining Pick]" })
            assert_eq(#added, 0, "a mining pick gets no line")

            -- Shield (classID 4, subclassID 6, INVTYPE_SHIELD) adds "Not an upgrade".
            local shieldItems = {
                [8001] = {
                    info = { name = "Welding Shield", link = "[Welding Shield]", quality = 2, itemLevel = 15, minLevel = nil, equipLoc = "INVTYPE_SHIELD", classID = 4, subclassID = 6 },
                    stats = { ITEM_MOD_STRENGTH_SHORT = 5 },
                },
            }
            _G.C_Item = fakeClient(shieldItems)
            handler(tooltip, { id = 8001, hyperlink = "[Welding Shield]" })
            local foundShield = string.find(added[1] or "", "Mehlo: not an upgrade", 1, true)
            assert_eq(foundShield ~= nil, true,
                "a shield beside a two-hander starts with Mehlo: not an upgrade, got "
                .. tostring(added[1]))
        end)
    end)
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
        function r:SetPoint(point) self.point = point end
        function r:SetSize() end
        function r:SetAtlas(atlas) self.atlas = atlas end
        function r:SetColorTexture(r1, g1, b1, a) self.color = { r1, g1, b1, a } end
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

-- The ammo slot joins the sheet only for a character that uses or
-- carries ammo: with it the refresh draws 20 slot buttons, without it
-- only the 19 sheet slots.

function tests.UIRefreshDrawsTheAmmoSlotOnlyForAmmoUsers(_, assert_eq)
    local saved = { UnitGUID = _G.UnitGUID, C_Item = _G.C_Item,
        SetItemButtonTexture = _G.SetItemButtonTexture }
    _G.UnitGUID = function() return "guid-h" end
    _G.C_Item = {
        GetItemInfoInstant = function(itemID) return itemID, nil, nil, nil, 134400 end,
        GetItemInfo = function() return nil end,
    }
    local drawn = 0
    _G.SetItemButtonTexture = function() drawn = drawn + 1 end
    local hunter = {
        guid = "guid-h", name = "Sila", class = "HUNTER", level = 40, lastSeen = 1,
        slots = { [1] = { itemID = 7000, link = "[Old Helm]", itemLevel = 10 } },
    }

    -- Case 1: a HUNTER that uses ammo, with a saved arrow in slot 0.
    hunter.usesAmmo = true
    hunter.slots[0] = { itemID = 2512, link = "[Rough Arrow]", itemLevel = 1 }
    ns.db = { version = 1, characters = { ["guid-h"] = hunter } }
    drawn = 0
    local ok1, err1 = pcall(ns.UI.Refresh)
    local case1 = drawn

    -- Case 2: the same HUNTER recorded without ammo.
    hunter.usesAmmo = false
    hunter.slots[0] = nil
    ns.db = { version = 1, characters = { ["guid-h"] = hunter } }
    drawn = 0
    local ok2, err2 = pcall(ns.UI.Refresh)
    local case2 = drawn

    -- Case 3: a record from before the field existed at all.
    hunter.usesAmmo = nil
    ns.db = { version = 1, characters = { ["guid-h"] = hunter } }
    drawn = 0
    local ok3, err3 = pcall(ns.UI.Refresh)
    local case3 = drawn
    for name, value in pairs(saved) do _G[name] = value end

    assert(ok1, err1)
    assert_eq(case1, 20, "case 1: the 19 sheet slots plus the ammo slot")
    assert(ok2, err2)
    assert_eq(case2, 19, "case 2: no ammo, the 19 sheet slots alone")
    assert(ok3, err3)
    assert_eq(case3, 19, "case 3: an old save shows no ammo slot and does not crash")
end

-- How old a saved character is, in words, for the header line.

function tests.AgeTextCoversEveryAgeBand(_, assert_eq)
    local now = 1000000
    assert_eq(UI.AgeText({ lastSeen = now }, true, now), "this character",
        "the current character is not aged at all")
    assert_eq(UI.AgeText(nil, false, now), "not recorded yet",
        "no record, nothing was stored")
    assert_eq(UI.AgeText({}, false, now), "not recorded yet",
        "a record without a stamp was never seen")
    assert_eq(UI.AgeText({ lastSeen = 0 }, false, now), "not recorded yet",
        "a zero stamp counts as never recorded")
    assert_eq(UI.AgeText({ lastSeen = now - 30 }, false, now), "recorded just now",
        "thirty seconds old is just now")
    assert_eq(UI.AgeText({ lastSeen = now - 300 }, false, now), "recorded 5 min ago",
        "five minutes old")
    assert_eq(UI.AgeText({ lastSeen = now - 10800 }, false, now), "recorded 3 h ago",
        "three hours old")
    assert_eq(UI.AgeText({ lastSeen = now - 86400 }, false, now), "recorded 1 day ago",
        "one day old, singular")
    assert_eq(UI.AgeText({ lastSeen = now - 259200 }, false, now), "recorded 3 days ago",
        "three days old, plural")
end

-- The big header line: the display name wrapped plainly, then the level
-- wrapped grey, with no grey wrapper at all when no level was read yet.

function tests.HeaderLineIsNameThenGreyLevel(_, assert_eq)
    local wrapName = function(text) return "<" .. text .. ">" end
    local wrapGrey = function(text) return "[" .. text .. "]" end
    local now = 1000000
    assert_eq(UI.HeaderLine({ name = "Sila", surname = "Dawnvale", level = 40 },
        true, now, wrapName, wrapGrey),
        "<Sila Dawnvale>[ \194\183 Level 40]",
        "display name, then the grey level")
    assert_eq(UI.HeaderLine({ name = "Sila", lastSeen = 0 }, false, now,
        wrapName, wrapGrey), "<Sila>",
        "no level yet, only the name")
    assert_eq(UI.HeaderLine({ name = "Sila", level = 0 }, false, now,
        wrapName, wrapGrey), "<Sila>",
        "level zero is not read yet")
    assert_eq(UI.HeaderLine(nil, false, now, wrapName, wrapGrey), "",
        "no record, empty line")
end

-- The muted second line under the header: the build summary, then the
-- context (the age), or the context alone when there is no build.

function tests.SubLineCarriesTheBuildThenTheContext(_, assert_eq)
    local now = 1000000
    assert_eq(UI.SubLine("Arcane 9 / Fire 0 / Frost 0", { name = "Sila" },
        true, now),
        "Arcane 9 / Fire 0 / Frost 0 \194\183 this character",
        "a build, then the current character's context")
    assert_eq(UI.SubLine("", { name = "Sila" }, true, now),
        "this character", "no build, only the context")
    assert_eq(UI.SubLine("Arms 11 / Fury 0 / Protection 0",
        { name = "Sila", lastSeen = now - 3 * 3600 }, false, now),
        "Arms 11 / Fury 0 / Protection 0 \194\183 recorded 3 h ago",
        "a build, then the age of another character")
    assert_eq(UI.SubLine("", { name = "Sila", lastSeen = 0 }, false, now),
        "not recorded yet", "no build, only the never-recorded context")
    assert_eq(UI.SubLine("Arms 1", nil, false, now), "Arms 1",
        "no record, the build alone")
    assert_eq(UI.SubLine("", nil, false, now), "",
        "no record and no build, empty line")
end

-- The header's font list and the fit rule: step down the list until the
-- measured line fits, fall back to the first font for unusable input,
-- and to the last one when nothing fits.

function tests.FitFontStepsDownUntilTheLineFits(_, assert_eq)
    assert_eq(#UI.HEADER_FONTS, 3, "three candidate fonts")
    assert_eq(UI.HEADER_FONTS[1], "GameFontHighlightLarge", "the large font first")
    local widths = {
        GameFontHighlightLarge = 300,
        GameFontHighlight = 240,
        GameFontHighlightSmall = 180,
    }
    local measure = function(font) return widths[font] end
    assert_eq(UI.FitFont(UI.HEADER_FONTS, 320, measure),
        "GameFontHighlightLarge", "the large font fits comfortably")
    assert_eq(UI.FitFont(UI.HEADER_FONTS, 300, measure),
        "GameFontHighlightLarge", "exactly fitting still fits")
    assert_eq(UI.FitFont(UI.HEADER_FONTS, 250, measure),
        "GameFontHighlight", "too wide, step down once")
    assert_eq(UI.FitFont(UI.HEADER_FONTS, 200, measure),
        "GameFontHighlightSmall", "still too wide, step down twice")
    assert_eq(UI.FitFont(UI.HEADER_FONTS, 100, measure),
        "GameFontHighlightSmall", "nothing fits, keep the last font")
    assert_eq(UI.FitFont(UI.HEADER_FONTS, nil, measure),
        "GameFontHighlightLarge", "no available width, the first font")
    assert_eq(UI.FitFont(UI.HEADER_FONTS, 0, measure),
        "GameFontHighlightLarge", "zero width, the first font")
    assert_eq(UI.FitFont(UI.HEADER_FONTS, -5, measure),
        "GameFontHighlightLarge", "negative width, the first font")
    assert_eq(UI.FitFont(UI.HEADER_FONTS, 0 / 0, measure),
        "GameFontHighlightLarge", "NaN width, the first font")
    assert_eq(UI.FitFont(UI.HEADER_FONTS, 320, function() return nil end),
        "GameFontHighlightLarge", "a measure that says nothing, the first font")
    assert_eq(UI.FitFont(UI.HEADER_FONTS, 320, function() return 0 / 0 end),
        "GameFontHighlightLarge", "a NaN measurement, the first font")
    assert_eq(UI.FitFont(UI.HEADER_FONTS, 320, function() return 1 / 0 end),
        "GameFontHighlightLarge", "an infinite measurement, the first font")
end

-- Characters the addon never saw itself come from other addons' saved
-- tables as unrecorded entries; the own table always wins, and the
-- siblings are read, never touched.

function tests.CharactersAddsSiblingOnlyCharactersAsUnrecorded(_, assert_eq)
    local db = { characters = {
        ["guid-a"] = { name = "Sila", surname = "Dawnvale", class = "ROGUE",
            level = 40, lastSeen = 1 },
    } }
    local firstSibling = { characters = {
        ["guid-sib1"] = { name = "Rival", surname = "Elm", class = "MAGE",
            level = 40, lastSeen = 123 },
    } }
    local secondSibling = { characters = {
        ["guid-sib1"] = { name = "Second", level = 20 },
        ["guid-sib2"] = { name = "Zed", surname = 5, class = 7, level = "40",
            lastSeen = 999 },
    } }
    local list = UI.Characters(db, {
        "junk",
        { characters = "junk" },
        { characters = { ["guid-x"] = { level = 40 },
            ["guid-a"] = { name = "Impostor", level = 10 } } },
        firstSibling,
        secondSibling,
    })
    assert_eq(#list, 3, "one own entry and two sibling-only ones")
    assert_eq(list[1].guid, "guid-a", "the own record is listed first")
    assert_eq(list[1].record.name, "Sila", "the own record wins its guid")
    assert_eq(list[1].unrecorded, nil, "own entries are recorded")
    assert_eq(list[2].guid, "guid-sib1", "the first sibling wins the guid clash")
    assert_eq(list[2].record.name, "Rival", "the first sibling's name is kept")
    assert_eq(list[2].record.surname, "Elm", "a string surname is copied")
    assert_eq(list[2].record.class, "MAGE", "a string class is copied")
    assert_eq(list[2].record.level, 40, "a numeric level is copied")
    assert_eq(list[2].record.lastSeen, 0, "unrecorded characters were never seen")
    assert_eq(list[2].unrecorded, true, "and they are marked unrecorded")
    assert_eq(list[2].record == firstSibling.characters["guid-sib1"], false,
        "the record is a fresh copy, not a reference")
    assert_eq(list[3].guid, "guid-sib2", "the second sibling-only character follows")
    assert_eq(list[3].record.name, "Zed", "the name alone survives the junk fields")
    assert_eq(list[3].record.surname, nil, "a non-string surname is dropped")
    assert_eq(list[3].record.class, nil, "a non-string class is dropped")
    assert_eq(list[3].record.level, nil, "a non-number level is dropped")
    assert_eq(list[3].unrecorded, true, "and this one is unrecorded too")
    list[3].record.name = "Hacked"
    assert_eq(secondSibling.characters["guid-sib2"].name, "Zed",
        "mutating the copy leaves the sibling alone")
    assert_eq(firstSibling.characters["guid-sib1"].level, 40,
        "the sibling table is unchanged afterwards")
end

function tests.EmptyMessageUnrecordedAsksToLogIn(_, assert_eq)
    assert_eq(UI.EmptyMessage({ unrecorded = true, record = { name = "Sila" } }),
        "Not recorded yet.\nLog in on Sila.",
        "an unrecorded character asks to be logged in")
end

-- Where a slot tooltip's item comes from: the worn item for yourself,
-- the link for anyone else, and nothing when there is no link.

function tests.SlotTooltipSourceReadsTheWornItemForYourself(_, assert_eq)
    assert_eq(UI.SlotTooltipSource(true, 1, nil), "inventory",
        "your own worn slot comes from the inventory")
    assert_eq(UI.SlotTooltipSource(true, 1, "[Old Helm]"), "inventory",
        "the worn item wins over the link")
    assert_eq(UI.SlotTooltipSource(true, "1", "[Old Helm]"), "link",
        "a non-number slot is no worn slot")
    assert_eq(UI.SlotTooltipSource(false, 1, "[Old Helm]"), "link",
        "another character's item comes from the link")
    assert_eq(UI.SlotTooltipSource(false, 1, nil), nil, "no link, no source")
    assert_eq(UI.SlotTooltipSource(nil, nil, nil), nil, "nothing known at all")
end

function tests.SlotTooltipSourceFallsBackToTheItemID(_, assert_eq)
    assert_eq(UI.SlotTooltipSource(true, 0, nil, 2515), "inventory",
        "the worn ammo slot with no link reads the worn item first")
    assert_eq(UI.SlotTooltipSource(false, 0, nil, 2515), "itemid",
        "another character's record with an id but no link")
    assert_eq(UI.SlotTooltipSource(false, 0, "[Arrow]", 2515), "link",
        "a link beats the id")
    assert_eq(UI.SlotTooltipSource(false, 0, nil, "2515"), nil,
        "a non-number id is no source")
    assert_eq(UI.SlotTooltipSource(false, 0, nil, nil), nil, "no id, no link, no source")
end

-- Whether a slot needs the missing-enchant mark: an enchantable slot
-- whose link carries no enchant id, unless the setting turned it off.

function tests.MissingEnchantFollowsTheMarkSetting(_, assert_eq)
    assert_eq(UI.NO_ENCHANT_TEXT, "No enchant", "the shared text for a missing enchant")
    local entry = { equipLoc = "INVTYPE_HEAD", link = "[Old Helm]" }
    assert_eq(UI.MissingEnchant(1, entry, nil), true, "no settings, the mark is on")
    assert_eq(UI.MissingEnchant(1, entry, {}), true, "an empty settings table keeps it on")
    assert_eq(UI.MissingEnchant(1, entry, { enchantMark = true }), true, "explicitly on")
    assert_eq(UI.MissingEnchant(1, entry, { enchantMark = false }), false,
        "the setting turns the mark off")
    assert_eq(UI.MissingEnchant(1,
        { equipLoc = "INVTYPE_HEAD",
          link = "|cff1eff00|Hitem:7000:1886::::::::15:::::|h[Helm]|h|r" }, nil),
        false, "an enchanted link needs no mark")
    assert_eq(UI.MissingEnchant(2, { equipLoc = "INVTYPE_NECK", link = "[Neck]" }, nil),
        false, "a neck cannot be enchanted")
    assert_eq(UI.MissingEnchant(1, nil, nil), false, "no entry, no mark")
    assert_eq(UI.MissingEnchant(1, "junk", nil), false, "a non-table entry, no mark")
end

-- The overlays' places: the level at the top left, and the missing
-- enchant mark a solid dim gold color at the bottom left, never an atlas.

function tests.ApplySlotOverlaysPutsLevelTopLeftAndQuietEnchantMark(_, assert_eq)
    local function region()
        local r = { shown = true }
        function r:SetPoint(point) self.point = point end
        function r:SetSize() end
        function r:SetAtlas(atlas) self.atlas = atlas end
        function r:SetColorTexture(r1, g1, b1, a) self.color = { r1, g1, b1, a } end
        function r:SetTextColor() end
        function r:SetText(text) self.text = text end
        function r:SetShown(shown) self.shown = shown end
        return r
    end
    local button = {}
    function button:CreateFontString() return region() end
    function button:CreateTexture() return region() end
    UI.ApplySlotOverlays(button, { level = 18, missingEnchant = true })
    assert_eq(button.mehloLevel.point, "TOPLEFT", "the item level sits at the top left")
    assert_eq(button.mehloEnchant.point, "BOTTOMLEFT", "the enchant mark sits at the bottom left")
    assert_eq(button.mehloEnchant.atlas, nil, "the mark is a solid color, never an atlas")
    local color = button.mehloEnchant.color
    assert_eq(color ~= nil, true, "the mark got a color")
    assert_eq(color[1] > color[2] and color[2] > color[3], true, "gold: red over green over blue")
    assert_eq(color[1] < 0.9, true, "not a bright color")
    assert_eq(color[2] >= 0.5, true, "enough green to keep it from reading red")
end

-- The two gear settings in the client's panel: registered by key out of
-- ns.db.settings as booleans, on by default, one checkbox per entry.

function tests.SettingsPanelRegistersTheTwoGearSettings(_, assert_eq)
    local saved = _G.Settings
    local registered, boxes, tooltips, added = {}, 0, {}, false
    _G.Settings = {
        RegisterVerticalLayoutCategory = function(name) return { name = name } end,
        RegisterAddOnSetting = function(_, variable, key, tbl, varType, label, default)
            registered[#registered + 1] = { variable = variable, key = key, tbl = tbl,
                varType = varType, label = label, default = default }
            return {}
        end,
        CreateCheckbox = function(_, setting, tooltip)
            boxes = boxes + 1
            tooltips[boxes] = tooltip
        end,
        RegisterAddOnCategory = function() added = true end,
    }
    -- Loaded lazily: only the settings test needs the panel file.
    local chunk = loadfile("MehloGear/Settings.lua")
    assert(chunk, "cannot load MehloGear/Settings.lua")
    chunk("MehloGear", ns)
    ns.db = ns.Gear.EnsureDB(nil)
    local ok, err = pcall(ns.Settings.RegisterCategory)
    _G.Settings = saved
    assert(ok, err)
    assert_eq(#registered, 2, "two settings")
    assert_eq(boxes, 2, "two checkboxes")
    assert_eq(added, true, "the category is added")
    assert_eq(registered[1].key, "enchantMark", "the enchant mark is registered first")
    assert_eq(registered[1].variable, "MEHLOGEAR_SHOW_ENCHANT_MARK", "a prefixed variable")
    assert_eq(registered[1].tbl, ns.db.settings, "bound into the saved settings")
    assert_eq(registered[1].varType, "boolean", "a boolean setting")
    assert_eq(registered[1].default, true, "the mark is on by default")
    assert_eq(registered[2].key, "tooltipLine", "the tooltip line follows")
    assert_eq(registered[2].variable, "MEHLOGEAR_SHOW_UPGRADE_LINE", "a prefixed variable")
    assert_eq(registered[2].tbl, ns.db.settings, "bound into the same settings table")
    assert_eq(registered[2].varType, "boolean", "a boolean setting")
    assert_eq(registered[2].default, true, "the line is on by default")
    assert_eq(type(ns.Settings.CHECKBOXES), "table", "the checkbox definitions")
    assert_eq(#ns.Settings.CHECKBOXES, 2, "two definitions")
    assert_eq(ns.Settings.CHECKBOXES[1].key, "enchantMark", "the mark is defined first")
    assert_eq(ns.Settings.CHECKBOXES[2].key, "tooltipLine", "the tooltip line is second")
    for index = 1, #ns.Settings.CHECKBOXES do
        local checkbox = ns.Settings.CHECKBOXES[index]
        assert_eq(type(checkbox.variable), "string", "a variable to register")
        assert_eq(type(checkbox.label), "string", "a label")
        assert_eq(#checkbox.label <= 28, true, "a label that fits the panel column")
        assert_eq(type(checkbox.tooltip), "string", "a tooltip")
        assert_eq(#checkbox.tooltip > 0, true, "a non-empty tooltip")
        assert_eq(tooltips[index], checkbox.tooltip, "the checkbox got the definition's tooltip")
    end
    ns.db = nil
end

-- The upgrade line follows its setting: off means a quiet tooltip, on
-- (or no settings table at all) keeps the verdict line.

function tests.TooltipLineFollowsTheSetting(_, assert_eq)
    local handler = postCalls[1].handler
    local added = {}
    local tooltip = {
        AddLine = function(_, text)
            added[#added + 1] = text
        end,
    }
    local restoreG = {
        UnitGUID = true, C_Item = true, GameTooltip = true, C_TooltipInfo = true,
        ITEM_SPELL_TRIGGER_ONEQUIP = true, ITEM_SPELL_TRIGGER_ONUSE = true,
        ITEM_SPELL_TRIGGER_ONPROC = true, ITEM_MOD_AGILITY = true,
        ITEM_MOD_STAMINA = true, ITEM_MOD_STRENGTH = true,
        ITEM_MOD_INTELLECT = true, ITEM_MOD_SPIRIT = true,
    }
    wrapAndSave(restoreG, function()
        _G.UnitGUID = function() return "guid-rogue" end
        _G.GameTooltip = tooltip
        _G.ITEM_SPELL_TRIGGER_ONEQUIP = "Equip:"
        _G.ITEM_SPELL_TRIGGER_ONUSE = "Use:"
        _G.ITEM_SPELL_TRIGGER_ONPROC = "Chance on hit:"
        _G.ITEM_MOD_AGILITY = "%c%d Agility"
        _G.ITEM_MOD_STAMINA = "%c%d Stamina"
        _G.ITEM_MOD_STRENGTH = "%c%d Strength"
        _G.ITEM_MOD_INTELLECT = "%c%d Intellect"
        _G.ITEM_MOD_SPIRIT = "%c%d Spirit"
        ns.db = { version = 1, settings = { tooltipLine = false }, characters = {
            ["guid-rogue"] = recordFor("guid-rogue", "ROGUE", 40, {
                [1] = { itemID = 7000, link = "[Old Helm]", itemLevel = 10, equipLoc = "INVTYPE_HEAD" },
            }) } }

        -- Worn [Old Helm] with AGI=3, ARMOR=20 scores 4.6 for a rogue (agi*1.4 + armor*0.02).
        -- Hovered [Bright Helm] with AGI=8, ARMOR=20 scores 11.6 (upgrade).
        local items = {
            ["[Old Helm]"] = {
                info = { name = "Old Helm", link = "[Old Helm]", quality = 2, itemLevel = 10, minLevel = nil, equipLoc = "INVTYPE_HEAD", classID = 4, subclassID = 2 },
                stats = { ITEM_MOD_AGILITY_SHORT = 3, RESISTANCE0_NAME = 20 },
            },
            [7001] = {
                info = { name = "Bright Helm", link = "[Bright Helm]", quality = 2, itemLevel = 15, minLevel = nil, equipLoc = "INVTYPE_HEAD", classID = 4, subclassID = 2 },
                stats = { ITEM_MOD_AGILITY_SHORT = 8, RESISTANCE0_NAME = 20 },
            },
        }
        _G.C_TooltipInfo = tooltipInfoFor(items)

        withVerified("ROGUE", function()
            -- tooltipLine = false adds no line.
            _G.C_Item = fakeClient(items)
            handler(tooltip, { id = 7001, hyperlink = "[Bright Helm]" })
            assert_eq(#added, 0, "tooltipLine false adds no line")

            -- tooltipLine = true adds the upgrade line.
            ns.db.settings.tooltipLine = true
            handler(tooltip, { id = 7001, hyperlink = "[Bright Helm]" })
            assert_eq(#added >= 1, true, "tooltipLine true adds at least one line")
            local foundSetting = string.find(added[1] or "", "Mehlo: upgrade", 1, true)
            assert_eq(foundSetting ~= nil, true,
                "tooltipLine true line starts with Mehlo: upgrade, got "
                .. tostring(added[1]))

            -- No settings table keeps the line on.
            ns.db.settings = nil
            handler(tooltip, { id = 7001, hyperlink = "[Bright Helm]" })
            assert_eq(#added, 4, "no settings table keeps the line on")
        end)
    end)
    ns.db = nil
end

-- Comparison is suppressed only for the logged-in character's own worn
-- item, which must not be judged against its own saved copy; other
-- characters' item links still get the usual comparison.

function tests.SuppressesComparisonOnlyForTheWornItem(_, assert_eq)
    assert_eq(UI.SuppressesComparison("inventory"), true,
        "the worn item must not compare against itself")
    assert_eq(UI.SuppressesComparison("link"), false,
        "another character's item link may be compared")
    assert_eq(UI.SuppressesComparison(nil), false,
        "no source, nothing to suppress")
end

-- The ammo slot is the client's slot 0, kept out of the 1..19 numbering.

function tests.AmmoSlotIsSlotZero(_, assert_eq)
    assert_eq(UI.AMMO_SLOT, 0, "the ammo slot is slot 0")
end

-- Whether a record wears an ammo item: either the record says so itself,
-- or a slot 0 entry holds an item.

function tests.ShowsAmmoByClassOrItem(_, assert_eq)
    assert_eq(UI.ShowsAmmo({ usesAmmo = true }), true, "the record says it uses ammo")
    assert_eq(UI.ShowsAmmo({ usesAmmo = false }), false, "the record says it does not")
    assert_eq(UI.ShowsAmmo({ usesAmmo = "yes" }), false, "only a real boolean counts")
    assert_eq(UI.ShowsAmmo({ slots = { [0] = { itemID = 2592 } } }), true,
        "a stored ammo item shows the slot")
    assert_eq(UI.ShowsAmmo({ slots = { [0] = "x" } }), false,
        "a non-table slot 0 entry shows nothing")
    assert_eq(UI.ShowsAmmo({ slots = { [0] = {} } }), false,
        "an entry without an item shows nothing")
    assert_eq(UI.ShowsAmmo({}), false, "no slots table, no ammo")
    assert_eq(UI.ShowsAmmo(nil), false, "no record, no ammo")
    assert_eq(UI.ShowsAmmo("junk"), false, "a non-table record, no ammo")
end

-- The ammo slot sits on the bottom row, after the three weapon slots.

function tests.SlotPositionPutsAmmoInTheBottomRow(_, assert_eq)
    local column, row = UI.SlotPosition(0)
    assert_eq(column, "bottom", "ammo on the bottom row")
    assert_eq(row, 4, "after the three weapon slots")
end

-- The sheet layout: a narrower window, both columns inset 8 pixels, and
-- the bottom row centred with a 41 pixel step, gaining the ammo slot.

function tests.SheetLayoutNarrowsTheWindowAndCentresTheBottomRow(_, assert_eq)
    local narrow = UI.SheetLayout(false)
    assert_eq(narrow ~= nil, true, "a layout without ammo")
    local wide = UI.SheetLayout(true)
    assert_eq(wide ~= nil, true, "a layout with ammo")
    assert_eq(narrow.width, wide.width, "the frame is built once")
    assert_eq(type(narrow.width) == "number", true, "a pixel width")
    assert_eq(narrow.width < 330, true, "narrower than the old width")
    assert_eq(narrow.width >= 2 * 8 + 160, true,
        "wide enough for the four-slot bottom row plus both edges")
    assert_eq(narrow.leftX, 8, "the left column's distance from the edge")
    assert_eq(narrow.rightX, -8, "the right column's offset from the edge")
    assert_eq(narrow.rightX, -narrow.leftX, "the edges mirror each other")
    assert_eq(#narrow.bottomSlots, 3, "three weapon slots without ammo")
    assert_eq(narrow.bottomSlots[1], 16, "main hand first")
    assert_eq(narrow.bottomSlots[2], 17, "off hand second")
    assert_eq(narrow.bottomSlots[3], 18, "ranged third")
    assert_eq(narrow.bottomX[16], -41, "main hand left of centre")
    assert_eq(narrow.bottomX[17], 0, "off hand at the centre")
    assert_eq(narrow.bottomX[18], 41, "ranged right of centre")
    assert_eq(narrow.bottomX[0], nil, "no ammo slot without ammo")
    assert_eq(#wide.bottomSlots, 4, "the ammo slot joins the row")
    assert_eq(wide.bottomSlots[1], 16, "main hand first")
    assert_eq(wide.bottomSlots[2], 17, "off hand second")
    assert_eq(wide.bottomSlots[3], 18, "ranged third")
    assert_eq(wide.bottomSlots[4], 0, "ammo last")
    assert_eq(wide.bottomX[16], -61.5, "main hand left of centre")
    assert_eq(wide.bottomX[17], -20.5, "off hand left of centre")
    assert_eq(wide.bottomX[18], 20.5, "ranged right of centre")
    assert_eq(wide.bottomX[0], 61.5, "ammo right of centre")
end

-- The item level line shown on the sheet and in a character row's
-- tooltip: the sheet's average, to one decimal, or nothing when no level
-- is known.

function tests.ItemLevelLineUsesOneDecimal(_, assert_eq)
    assert_eq(UI.ItemLevelLine({ slots = {
        [1] = { itemID = 1, itemLevel = 10 },
        [2] = { itemID = 1, itemLevel = 15 },
    } }), "Item level 12.5", "12.5 keeps its decimal")
    assert_eq(UI.ItemLevelLine({ slots = {
        [1] = { itemID = 1, itemLevel = 10 },
        [2] = { itemID = 1, itemLevel = 14 },
    } }), "Item level 12.0", "a whole average still shows one decimal")
    assert_eq(UI.ItemLevelLine({ slots = {
        [1] = { itemID = 1 },
    } }), nil, "no known level, no line")
    assert_eq(UI.ItemLevelLine({}), nil, "no slots, no line")
    assert_eq(UI.ItemLevelLine(nil), nil, "no record, no line")
end

-- The ammo slot never counts toward the average item level, neither in
-- the sheet's average itself nor in the line built on it.

function tests.AverageItemLevelIgnoresTheAmmoSlot(_, assert_eq)
    local plain = { slots = {
        [1] = { itemID = 1, itemLevel = 10 },
        [2] = { itemID = 1, itemLevel = 15 },
    } }
    assert_eq(UI.AverageItemLevel(plain), 12.5, "the average without ammo")
    local withAmmo = { slots = {
        [0] = { itemID = 1, itemLevel = 99 },
        [1] = { itemID = 1, itemLevel = 10 },
        [2] = { itemID = 1, itemLevel = 15 },
    } }
    assert_eq(UI.AverageItemLevel(withAmmo), 12.5,
        "a slot 0 level does not change the average")
    assert_eq(UI.ItemLevelLine(withAmmo), "Item level 12.5",
        "the item level line ignores the ammo slot too")
end

local function newItemRecordFor(guid, class, level, slots, extra)
    extra = extra or {}
    local r = {
        guid = guid, name = "Tester", class = class, level = level, lastSeen = 1,
        slots = slots or {},
    }
    for key, value in pairs(extra) do
        r[key] = value
    end
    return r
end

-- Build a fake C_Item that records every link passed to GetItemStats.
local function recordingClient(items, calls)
    calls = calls or {}
    -- Build a lookup that maps both ids and links to the same spec.
    local lookup = {}
    for key, spec in pairs(items) do
        local keyStr = type(key) == "string" and key or tostring(key)
        lookup[keyStr] = spec
        if spec.info and spec.info.link then
            lookup[spec.info.link] = spec
        end
    end
    local client = {}
    function client.GetItemInfo(linkOrId)
        local key = type(linkOrId) == "string" and linkOrId or tostring(linkOrId)
        local spec = lookup[key]
        if spec == nil then
            return nil
        end
        local info = spec.info
        if info == nil then
            return nil
        end
        return info.name, info.link, info.quality, info.itemLevel, info.minLevel,
            "Armor", "Leather", 1, info.equipLoc, 0, 0, info.classID, info.subclassID, 0, 0, nil
    end
    function client.GetItemInfoInstant(linkOrId)
        local key = type(linkOrId) == "string" and linkOrId or tostring(linkOrId)
        local spec = lookup[key]
        if spec == nil then
            return nil
        end
        local info = spec.info
        if info == nil then
            return nil
        end
        return info.link or key, "Armor", "Leather", info.equipLoc, 0, info.classID, info.subclassID
    end
    function client.GetItemStats(link)
        local key = type(link) == "string" and link or tostring(link)
        local spec = lookup[key]
        calls[#calls + 1] = key
        if spec == nil then
            return nil
        end
        return spec.stats
    end
    function client.GetItemSpell(link)
        return nil
    end
    return client, calls
end

-- Tooltip.ReadLines: maps the tooltip data into the {left, right, red}
-- format used by the judge.

function tests.TooltipReadLinesMapsTheLines(_, assert_eq)
    local tipApi = {
        GetHyperlink = function()
            return {
                lines = {
                    { leftText = "Name" },
                    { leftText = "Cloth", leftColor = { r = 1, g = 0.125, b = 0.125 } },
                    { leftText = "+5 Agility", rightText = "Speed 2.60", leftColor = { r = 1, g = 1, b = 1 } },
                    "junk",
                },
            }
        end,
    }
    local result = Tooltip.ReadLines(tipApi, "[Link]")
    assert_eq(#result, 3, "three table entries returned")
    assert_eq(result[1].left, "Name", "first line left text")
    assert_eq(result[1].red, false, "name is not red")
    assert_eq(result[2].left, "Cloth", "second line left text")
    assert_eq(result[2].red, true, "cloth is red")
    assert_eq(result[3].left, "+5 Agility", "third line left text")
    assert_eq(result[3].right, "Speed 2.60", "third line right text")
    assert_eq(result[3].red, false, "white text is not red")

    -- A red rightColor also marks the line red.
    tipApi = {
        GetHyperlink = function()
            return {
                lines = {
                    { leftText = "Dagger", rightText = "Speed 1.80", rightColor = { r = 1, g = 0, b = 0 } },
                },
            }
        end,
    }
    result = Tooltip.ReadLines(tipApi, "[Link]")
    assert_eq(#result, 1, "one line returned")
    assert_eq(result[1].red, true, "red rightColor marks the line red")
end

function tests.TooltipReadLinesIsSafe(_, assert_eq)
    -- Empty tipApi returns nil.
    assert_eq(Tooltip.ReadLines({}, "[Link]"), nil, "empty tipApi returns nil")

    -- GetHyperlink that errors returns nil.
    local tipApi = {
        GetHyperlink = function() error("boom") end,
    }
    assert_eq(Tooltip.ReadLines(tipApi, "[Link]"), nil, "error in GetHyperlink returns nil")

    -- lines that is not a table returns nil.
    tipApi = {
        GetHyperlink = function() return { lines = "x" } end,
    }
    assert_eq(Tooltip.ReadLines(tipApi, "[Link]"), nil, "non-table lines returns nil")

    -- A non-string link returns nil.
    tipApi = {
        GetHyperlink = function() return { lines = {} } end,
    }
    assert_eq(Tooltip.ReadLines(tipApi, 123), nil, "non-string link returns nil")

    -- A nil tipApi returns nil.
    assert_eq(Tooltip.ReadLines(nil, "[Link]"), nil, "nil tipApi returns nil")
end

-- TooltipHandlerSeesTooltipLines: when C_TooltipInfo is available the
-- handler uses tooltip lines to decide wearability.

function tests.TooltipHandlerSeesTooltipLines(_, assert_eq)
    local handler = postCalls[1].handler
    local added = {}
    local tooltip = {
        AddLine = function(_, text)
            added[#added + 1] = text
        end,
    }
    local restoreG = {
        UnitGUID = true, C_Item = true, GameTooltip = true, C_TooltipInfo = true,
        ITEM_SPELL_TRIGGER_ONEQUIP = true, ITEM_SPELL_TRIGGER_ONUSE = true,
        ITEM_SPELL_TRIGGER_ONPROC = true, ITEM_MOD_AGILITY = true,
    }
    wrapAndSave(restoreG, function()
        _G.UnitGUID = function() return "guid-rogue" end
        _G.GameTooltip = tooltip
        _G.ITEM_SPELL_TRIGGER_ONEQUIP = "Equip:"
        _G.ITEM_SPELL_TRIGGER_ONUSE = "Use:"
        _G.ITEM_SPELL_TRIGGER_ONPROC = "Chance on hit:"
        _G.ITEM_MOD_AGILITY = "%c%d Agility"

        -- The worn helm: Old Helm with +3 Agility.
        local wornItems = {
            [7000] = {
                info = { name = "Old Helm", link = "[Old Helm]", quality = 2, itemLevel = 10, minLevel = nil, equipLoc = "INVTYPE_HEAD", classID = 4, subclassID = 2 },
                stats = { ITEM_MOD_AGILITY_SHORT = 3, RESISTANCE0_NAME = 20 },
            },
        }
        ns.db = { version = 1, characters = { ["guid-rogue"] = recordFor("guid-rogue", "ROGUE", 40, {
            [1] = { itemID = 7000, link = "[Old Helm]", itemLevel = 10, equipLoc = "INVTYPE_HEAD" },
        }) } }

        -- Case 1: A better helm (+8 Agility) with generated lines -> "Upgrade".
        local hoverItems = {
            [7001] = {
                info = { name = "Bright Helm", link = "[Bright Helm]", quality = 2, itemLevel = 15, minLevel = nil, equipLoc = "INVTYPE_HEAD", classID = 4, subclassID = 2 },
                stats = { ITEM_MOD_AGILITY_SHORT = 8, RESISTANCE0_NAME = 20 },
            },
        }
        local hoverLines = {
            { leftText = "Bright Helm" },
            { leftText = "+8 Agility" },
        }
        local wornLines = {
            { leftText = "Old Helm" },
            { leftText = "+3 Agility" },
        }

        -- C_TooltipInfo.GetHyperlink returns lines for the link.
        _G.C_TooltipInfo = {
            GetHyperlink = function(link)
                if link == "[Bright Helm]" then
                    return { lines = hoverLines }
                elseif link == "[Old Helm]" then
                    return { lines = wornLines }
                end
                return nil
            end,
        }

        -- The gear slot needs GetItemStats for the worn item; the hover
        -- item stats come through the normal C_Item path.
        -- C_Item.GetItemStats returns stats for both links.
        local allItems = {}
        for k, v in pairs(wornItems) do allItems[k] = v end
        for k, v in pairs(hoverItems) do allItems[k] = v end
        _G.C_Item = fakeClient(allItems)
        -- Also ensure GetItemInfo works: the worn stats path in Judge
        -- calls GetItemStats with the worn link, which fakeClient already
        -- covers.  GetItemInfo also needs to work for itemInModel's
        -- setIDOf check.  The fakeClient already returns info for both ids.

        withVerified("ROGUE", function()
            handler(tooltip, { id = 7001, hyperlink = "[Bright Helm]" })
            -- Two lines: verdict text and grey reason.
            assert_eq(#added >= 1, true, "at least one line added with tooltip lines available")
            local foundUp = string.find(added[1] or "", "Mehlo: upgrade", 1, true)
            assert_eq(foundUp ~= nil, true,
                "a better helm starts with Mehlo: upgrade, got "
                .. tostring(added[1]))
        end)

        -- Case 2: A hovered helm with a red line (Plate, leftColor red) -> "Not an upgrade".
        added = {}
        ns.db = { version = 1, characters = { ["guid-rogue"] = recordFor("guid-rogue", "ROGUE", 40, {
            [1] = { itemID = 7000, link = "[Old Helm]", itemLevel = 10, equipLoc = "INVTYPE_HEAD" },
        }) } }
        _G.C_TooltipInfo = {
            GetHyperlink = function(link)
                if link == "[Bright Helm]" then
                    return { lines = {
                        { leftText = "Bright Helm" },
                        { leftText = "Plate", leftColor = { r = 1, g = 0, b = 0 } },
                        { leftText = "+8 Agility" },
                    } }
                elseif link == "[Old Helm]" then
                    return { lines = wornLines }
                end
                return nil
            end,
        }
        withVerified("ROGUE", function()
            handler(tooltip, { id = 7001, hyperlink = "[Bright Helm]" })
            assert_eq(#added, 2, "two lines added for red line item")
            local foundRed = string.find(added[1] or "", "Mehlo: not an upgrade", 1, true)
            assert_eq(foundRed ~= nil, true,
                "red line starts with Mehlo: not an upgrade, got "
                .. tostring(added[1]))
            assert_eq(added[2], "You cannot use this item",
                "second line is the reason, got " .. tostring(added[2]))
        end)
    end)
    ns.db = nil
end

function tests.TooltipJudgesTheSuffixedLinkFromTheHyperlink(_, assert_eq)
    local handler = postCalls[1].handler
    local added = {}
    local tooltip = {
        AddLine = function(_, text, r, g, b)
            added[#added + 1] = { text = text, r = r, g = g, b = b }
        end,
    }
    local restoreG = {
        UnitGUID = true, C_Item = true, GameTooltip = true, C_TooltipInfo = true,
        ITEM_SPELL_TRIGGER_ONEQUIP = true, ITEM_SPELL_TRIGGER_ONUSE = true,
        ITEM_SPELL_TRIGGER_ONPROC = true, ITEM_MOD_AGILITY = true,
        ITEM_MOD_STAMINA = true, ITEM_MOD_STRENGTH = true,
        ITEM_MOD_INTELLECT = true, ITEM_MOD_SPIRIT = true,
    }
    wrapAndSave(restoreG, function()
        _G.UnitGUID = function() return "guid-hunter" end
        _G.GameTooltip = tooltip
        _G.ITEM_SPELL_TRIGGER_ONEQUIP = "Equip:"
        _G.ITEM_SPELL_TRIGGER_ONUSE = "Use:"
        _G.ITEM_SPELL_TRIGGER_ONPROC = "Chance on hit:"
        _G.ITEM_MOD_AGILITY = "%c%d Agility"
        _G.ITEM_MOD_STAMINA = "%c%d Stamina"
        _G.ITEM_MOD_STRENGTH = "%c%d Strength"
        _G.ITEM_MOD_INTELLECT = "%c%d Intellect"
        _G.ITEM_MOD_SPIRIT = "%c%d Spirit"
        ns.db = { version = 1, characters = { ["guid-hunter"] = newItemRecordFor("guid-hunter", "HUNTER", 26, {
            [15] = { itemID = 101, link = "[Dark Leather Cloak]", itemLevel = 12, equipLoc = "INVTYPE_CLOAK" },
        }) } }

        -- Worn [Dark Leather Cloak]: STR=2, AGI=3, ARMOR=18 scores 7.76 for a hunter
        -- (str*0.4 + agi*2.2 + armor*0.02).
        -- The suffixed link is keyed by its link string, separate from the plain id.
        -- Hovered [Battleforge Cloak of the Monkey]: AGI=3, STA=3, ARMOR=20 scores 8.2 (upgrade).
        local items = {
            ["[Dark Leather Cloak]"] = {
                info = { name = "Dark Leather Cloak", link = "[Dark Leather Cloak]", quality = 2, itemLevel = 12, minLevel = nil, equipLoc = "INVTYPE_CLOAK", classID = 4, subclassID = 1 },
                stats = { ITEM_MOD_STRENGTH_SHORT = 2, ITEM_MOD_AGILITY_SHORT = 3, RESISTANCE0_NAME = 18 },
            },
            [2001] = {
                info = { name = "Battleforge Cloak", link = "[Battleforge Cloak]", quality = 2, itemLevel = 15, minLevel = nil, equipLoc = "INVTYPE_CLOAK", classID = 4, subclassID = 1 },
                stats = { RESISTANCE0_NAME = 20 },
            },
            ["[Battleforge Cloak of the Monkey]"] = {
                info = { name = "Battleforge Cloak of the Monkey", link = "[Battleforge Cloak of the Monkey]", quality = 2, itemLevel = 15, minLevel = nil, equipLoc = "INVTYPE_CLOAK", classID = 4, subclassID = 1 },
                stats = { ITEM_MOD_AGILITY_SHORT = 3, ITEM_MOD_STAMINA_SHORT = 3, RESISTANCE0_NAME = 20 },
            },
        }
        _G.C_TooltipInfo = tooltipInfoFor(items)

        withVerified("HUNTER", function()
            local statsCalls = {}
            _G.C_Item, statsCalls = recordingClient(items, statsCalls)
            handler(tooltip, { id = 2001, hyperlink = "[Battleforge Cloak of the Monkey]" })
            local foundMehlo = string.find(added[1].text or "", "Mehlo: upgrade", 1, true)
            assert_eq(foundMehlo ~= nil, true,
                "suffixed link line starts with Mehlo: upgrade, got "
                .. tostring(added[1].text))
            assert_eq(added[1].g > added[1].r, true, "and the line is green")

            -- The judged stats came from the suffixed link, not the plain one.
            local foundSuffixed = false
            local foundPlain = false
            for _, link in ipairs(statsCalls) do
                if link == "[Battleforge Cloak of the Monkey]" then
                    foundSuffixed = true
                end
                if link == "[Battleforge Cloak]" then
                    foundPlain = true
                end
            end
            assert_eq(foundSuffixed, true,
                "the suffixed link was passed to GetItemStats")
            assert_eq(foundPlain, false,
                "the plain [Battleforge Cloak] was not passed to GetItemStats")
        end)
    end)
    ns.db = nil
end

function tests.TooltipResolvesAGuidToTheSuffixedLink(_, assert_eq)
    local handler = postCalls[1].handler
    local added = {}
    local tooltip = {
        AddLine = function(_, text, r, g, b)
            added[#added + 1] = { text = text, r = r, g = g, b = b }
        end,
    }
    local restoreG = {
        UnitGUID = true, C_Item = true, GameTooltip = true, C_TooltipInfo = true,
        ITEM_SPELL_TRIGGER_ONEQUIP = true, ITEM_SPELL_TRIGGER_ONUSE = true,
        ITEM_SPELL_TRIGGER_ONPROC = true, ITEM_MOD_AGILITY = true,
        ITEM_MOD_STAMINA = true, ITEM_MOD_STRENGTH = true,
        ITEM_MOD_INTELLECT = true, ITEM_MOD_SPIRIT = true,
    }
    wrapAndSave(restoreG, function()
        _G.UnitGUID = function() return "guid-hunter" end
        _G.GameTooltip = tooltip
        _G.ITEM_SPELL_TRIGGER_ONEQUIP = "Equip:"
        _G.ITEM_SPELL_TRIGGER_ONUSE = "Use:"
        _G.ITEM_SPELL_TRIGGER_ONPROC = "Chance on hit:"
        _G.ITEM_MOD_AGILITY = "%c%d Agility"
        _G.ITEM_MOD_STAMINA = "%c%d Stamina"
        _G.ITEM_MOD_STRENGTH = "%c%d Strength"
        _G.ITEM_MOD_INTELLECT = "%c%d Intellect"
        _G.ITEM_MOD_SPIRIT = "%c%d Spirit"
        ns.db = { version = 1, characters = { ["guid-hunter"] = newItemRecordFor("guid-hunter", "HUNTER", 26, {
            [15] = { itemID = 101, link = "[Dark Leather Cloak]", itemLevel = 12, equipLoc = "INVTYPE_CLOAK" },
        }) } }

        local items = {
            ["[Dark Leather Cloak]"] = {
                info = { name = "Dark Leather Cloak", link = "[Dark Leather Cloak]", quality = 2, itemLevel = 12, minLevel = nil, equipLoc = "INVTYPE_CLOAK", classID = 4, subclassID = 1 },
                stats = { ITEM_MOD_STRENGTH_SHORT = 2, ITEM_MOD_AGILITY_SHORT = 3, RESISTANCE0_NAME = 18 },
            },
            [2001] = {
                info = { name = "Battleforge Cloak", link = "[Battleforge Cloak]", quality = 2, itemLevel = 15, minLevel = nil, equipLoc = "INVTYPE_CLOAK", classID = 4, subclassID = 1 },
                stats = { RESISTANCE0_NAME = 20 },
            },
            ["[Battleforge Cloak of the Monkey]"] = {
                info = { name = "Battleforge Cloak of the Monkey", link = "[Battleforge Cloak of the Monkey]", quality = 2, itemLevel = 15, minLevel = nil, equipLoc = "INVTYPE_CLOAK", classID = 4, subclassID = 1 },
                stats = { ITEM_MOD_AGILITY_SHORT = 3, ITEM_MOD_STAMINA_SHORT = 3, RESISTANCE0_NAME = 20 },
            },
        }
        _G.C_TooltipInfo = tooltipInfoFor(items)

        -- Record which guid was asked for.
        local askedGuid = nil
        _G.C_Item = {
            GetItemLinkByGUID = function(guid)
                askedGuid = guid
                return "[Battleforge Cloak of the Monkey]"
            end,
        }
        -- Ensure the handler also has a GetItemStats route that resolves
        -- the suffixed link.  The handler calls GetItemStats on C_Item.
        -- We override GetItemStats on the same C_Item.
        function _G.C_Item.GetItemInfo(linkOrId)
            local key = type(linkOrId) == "string" and linkOrId or tostring(linkOrId)
            local spec
            for _, s in pairs(items) do
                if type(s) == "table" and type(s.info) == "table" then
                    if s.info.link == key or tostring(s.info.link) == key then
                        spec = s
                        break
                    end
                end
            end
            if spec == nil then
                for _, s in pairs(items) do
                    if type(s) == "table" and type(s.info) == "table" then
                        for k, v in pairs(items) do
                            if tostring(k) == key and type(v) == "table" and type(v.info) == "table" then
                                spec = v
                                break
                            end
                        end
                        if spec then break end
                    end
                end
            end
            if spec == nil then
                return nil
            end
            local info = spec.info
            return info.name, info.link, info.quality, info.itemLevel, info.minLevel,
                "Armor", "Leather", 1, info.equipLoc, 0, 0, info.classID, info.subclassID, 0, 0, nil
        end
        function _G.C_Item.GetItemInfoInstant(linkOrId)
            local key = type(linkOrId) == "string" and linkOrId or tostring(linkOrId)
            local spec
            for _, s in pairs(items) do
                if type(s) == "table" and type(s.info) == "table" and s.info.link == key then
                    spec = s
                    break
                end
            end
            if spec == nil then
                for k, v in pairs(items) do
                    if tostring(k) == key and type(v) == "table" and type(v.info) == "table" then
                        spec = v
                        break
                    end
                end
            end
            if spec == nil then
                return nil
            end
            local info = spec.info
            return info.link or key, "Armor", "Leather", info.equipLoc, 0, info.classID, info.subclassID
        end
        function _G.C_Item.GetItemStats(link)
            local key = type(link) == "string" and link or tostring(link)
            local spec
            for _, s in pairs(items) do
                if type(s) == "table" and type(s.info) == "table" and s.info.link == key then
                    spec = s
                    break
                end
            end
            if spec == nil then
                for k, v in pairs(items) do
                    if tostring(k) == key and type(v) == "table" and type(v.info) == "table" then
                        spec = v
                        break
                    end
                end
            end
            if spec == nil then
                return nil
            end
            return spec.stats
        end
        function _G.C_Item.GetItemSpell(link)
            return nil
        end

        withVerified("HUNTER", function()
            handler(tooltip, { id = 2001, guid = "Item-1-0-ABC", hyperlink = "[Battleforge Cloak]" })
            local foundMehlo = string.find(added[1].text or "", "Mehlo: upgrade", 1, true)
            assert_eq(foundMehlo ~= nil, true,
                "guid-resolved link line starts with Mehlo: upgrade, got "
                .. tostring(added[1].text))
            assert_eq(added[1].g > added[1].r, true, "and the line is green")

            -- The guid was asked for.
            assert_eq(askedGuid, "Item-1-0-ABC",
                "C_Item.GetItemLinkByGUID was called with the guid, got "
                .. tostring(askedGuid))
        end)
    end)
    ns.db = nil
end

function tests.TooltipGivesNoVerdictWhenNoLinkResolves(_, assert_eq)
    local handler = postCalls[1].handler
    local added = {}
    local tooltip = {
        AddLine = function(_, text, r, g, b)
            added[#added + 1] = { text = text, r = r, g = g, b = b }
        end,
    }
    local restoreG = {
        UnitGUID = true, C_Item = true, GameTooltip = true, C_TooltipInfo = true,
        ITEM_SPELL_TRIGGER_ONEQUIP = true, ITEM_SPELL_TRIGGER_ONUSE = true,
        ITEM_SPELL_TRIGGER_ONPROC = true, ITEM_MOD_AGILITY = true,
        ITEM_MOD_STAMINA = true, ITEM_MOD_STRENGTH = true,
        ITEM_MOD_INTELLECT = true, ITEM_MOD_SPIRIT = true,
    }
    wrapAndSave(restoreG, function()
        _G.UnitGUID = function() return "guid-hunter" end
        _G.GameTooltip = tooltip
        _G.ITEM_SPELL_TRIGGER_ONEQUIP = "Equip:"
        _G.ITEM_SPELL_TRIGGER_ONUSE = "Use:"
        _G.ITEM_SPELL_TRIGGER_ONPROC = "Chance on hit:"
        _G.ITEM_MOD_AGILITY = "%c%d Agility"
        _G.ITEM_MOD_STAMINA = "%c%d Stamina"
        _G.ITEM_MOD_STRENGTH = "%c%d Strength"
        _G.ITEM_MOD_INTELLECT = "%c%d Intellect"
        _G.ITEM_MOD_SPIRIT = "%c%d Spirit"

        -- Same items shape as TooltipJudgesTheSuffixedLinkFromTheHyperlink.
        local items = {
            ["[Dark Leather Cloak]"] = {
                info = { name = "Dark Leather Cloak", link = "[Dark Leather Cloak]", quality = 2, itemLevel = 12, minLevel = nil, equipLoc = "INVTYPE_CLOAK", classID = 4, subclassID = 1 },
                stats = { ITEM_MOD_STRENGTH_SHORT = 2, ITEM_MOD_AGILITY_SHORT = 3, RESISTANCE0_NAME = 18 },
            },
            [2001] = {
                info = { name = "Battleforge Cloak", link = "[Battleforge Cloak]", quality = 2, itemLevel = 15, minLevel = nil, equipLoc = "INVTYPE_CLOAK", classID = 4, subclassID = 1 },
                stats = { RESISTANCE0_NAME = 20 },
            },
            ["[Battleforge Cloak of the Monkey]"] = {
                info = { name = "Battleforge Cloak of the Monkey", link = "[Battleforge Cloak of the Monkey]", quality = 2, itemLevel = 15, minLevel = nil, equipLoc = "INVTYPE_CLOAK", classID = 4, subclassID = 1 },
                stats = { ITEM_MOD_AGILITY_SHORT = 3, ITEM_MOD_STAMINA_SHORT = 3, RESISTANCE0_NAME = 20 },
            },
        }
        _G.C_TooltipInfo = tooltipInfoFor(items)
        ns.db = { version = 1, characters = { ["guid-hunter"] = newItemRecordFor("guid-hunter", "HUNTER", 26, {
            [15] = { itemID = 101, link = "[Dark Leather Cloak]", itemLevel = 12, equipLoc = "INVTYPE_CLOAK" },
        }) } }

        withVerified("HUNTER", function()
            -- Case 1: data has only id 2001, no hyperlink, no guid.
            -- The bare id 2001 WOULD produce a verdict if the handler fell
            -- back to it, but with no link the handler has nothing to show.
            _G.C_Item = recordingClient(items)
            added = {}
            handler(tooltip, { id = 2001 })
            assert_eq(#added, 0, "no link at all adds no line")

            -- Case 2: data has guid but GetItemLinkByGUID returns nil.
            _G.C_Item.GetItemLinkByGUID = function() return nil end
            added = {}
            handler(tooltip, { id = 2001, guid = "Item-1-0-ABC" })
            assert_eq(#added, 0, "guid that returns nil adds no line")

            -- Case 3: data has guid but GetItemLinkByGUID errors.
            _G.C_Item.GetItemLinkByGUID = function() error("boom") end
            added = {}
            handler(tooltip, { id = 2001, guid = "g" })
            assert_eq(#added, 0, "guid that errors adds no line")

            -- Case 4: data has empty hyperlink.
            _G.C_Item = recordingClient(items)
            _G.C_Item.GetItemLinkByGUID = function() return nil end
            added = {}
            handler(tooltip, { id = 2001, hyperlink = "" })
            assert_eq(#added, 0, "empty hyperlink adds no line")

            -- Case 5 (positive control): data has a valid hyperlink.
            -- The harness can produce a line when a link is available.
            _G.C_Item = recordingClient(items)
            added = {}
            handler(tooltip, { id = 2001, hyperlink = "[Battleforge Cloak]" })
            local foundMehlo = string.find((added[1] or {}).text or "", "Mehlo:", 1, true)
            assert_eq(foundMehlo ~= nil, true,
                "a normal link produces a Mehlo: line, got "
                .. tostring((added[1] or {}).text))
        end)
    end)
    ns.db = nil
end

function tests.TooltipGuidFallsBackToTheHyperlinkWhenItDoesNotResolve(_, assert_eq)
    local handler = postCalls[1].handler
    local added = {}
    local tooltip = {
        AddLine = function(_, text, r, g, b)
            added[#added + 1] = { text = text, r = r, g = g, b = b }
        end,
    }
    local restoreG = {
        UnitGUID = true, C_Item = true, GameTooltip = true, C_TooltipInfo = true,
        ITEM_SPELL_TRIGGER_ONEQUIP = true, ITEM_SPELL_TRIGGER_ONUSE = true,
        ITEM_SPELL_TRIGGER_ONPROC = true, ITEM_MOD_AGILITY = true,
        ITEM_MOD_STAMINA = true, ITEM_MOD_STRENGTH = true,
        ITEM_MOD_INTELLECT = true, ITEM_MOD_SPIRIT = true,
    }
    wrapAndSave(restoreG, function()
        _G.UnitGUID = function() return "guid-hunter" end
        _G.GameTooltip = tooltip
        _G.ITEM_SPELL_TRIGGER_ONEQUIP = "Equip:"
        _G.ITEM_SPELL_TRIGGER_ONUSE = "Use:"
        _G.ITEM_SPELL_TRIGGER_ONPROC = "Chance on hit:"
        _G.ITEM_MOD_AGILITY = "%c%d Agility"
        _G.ITEM_MOD_STAMINA = "%c%d Stamina"
        _G.ITEM_MOD_STRENGTH = "%c%d Strength"
        _G.ITEM_MOD_INTELLECT = "%c%d Intellect"
        _G.ITEM_MOD_SPIRIT = "%c%d Spirit"
        ns.db = { version = 1, characters = { ["guid-hunter"] = newItemRecordFor("guid-hunter", "HUNTER", 26, {
            [15] = { itemID = 101, link = "[Dark Leather Cloak]", itemLevel = 12, equipLoc = "INVTYPE_CLOAK" },
        }) } }

        local items = {
            ["[Dark Leather Cloak]"] = {
                info = { name = "Dark Leather Cloak", link = "[Dark Leather Cloak]", quality = 2, itemLevel = 12, minLevel = nil, equipLoc = "INVTYPE_CLOAK", classID = 4, subclassID = 1 },
                stats = { ITEM_MOD_STRENGTH_SHORT = 2, ITEM_MOD_AGILITY_SHORT = 3, RESISTANCE0_NAME = 18 },
            },
            [2001] = {
                info = { name = "Battleforge Cloak", link = "[Battleforge Cloak]", quality = 2, itemLevel = 15, minLevel = nil, equipLoc = "INVTYPE_CLOAK", classID = 4, subclassID = 1 },
                stats = { RESISTANCE0_NAME = 20 },
            },
            ["[Battleforge Cloak of the Monkey]"] = {
                info = { name = "Battleforge Cloak of the Monkey", link = "[Battleforge Cloak of the Monkey]", quality = 2, itemLevel = 15, minLevel = nil, equipLoc = "INVTYPE_CLOAK", classID = 4, subclassID = 1 },
                stats = { ITEM_MOD_AGILITY_SHORT = 3, ITEM_MOD_STAMINA_SHORT = 3, RESISTANCE0_NAME = 20 },
            },
        }
        _G.C_TooltipInfo = tooltipInfoFor(items)

        _G.C_Item = {
            GetItemLinkByGUID = function() return nil end,
            GetItemInfo = function(linkOrId)
                local key = type(linkOrId) == "string" and linkOrId or tostring(linkOrId)
                local spec
                for _, s in pairs(items) do
                    if type(s) == "table" and type(s.info) == "table" and s.info.link == key then
                        spec = s
                        break
                    end
                end
                if spec == nil then
                    for k, v in pairs(items) do
                        if tostring(k) == key and type(v) == "table" and type(v.info) == "table" then
                            spec = v
                            break
                        end
                    end
                end
                if spec == nil then
                    return nil
                end
                local info = spec.info
                return info.name, info.link, info.quality, info.itemLevel, info.minLevel,
                    "Armor", "Leather", 1, info.equipLoc, 0, 0, info.classID, info.subclassID, 0, 0, nil
            end,
            GetItemInfoInstant = function(linkOrId)
                local key = type(linkOrId) == "string" and linkOrId or tostring(linkOrId)
                local spec
                for _, s in pairs(items) do
                    if type(s) == "table" and type(s.info) == "table" and s.info.link == key then
                        spec = s
                        break
                    end
                end
                if spec == nil then
                    for k, v in pairs(items) do
                        if tostring(k) == key and type(v) == "table" and type(v.info) == "table" then
                            spec = v
                            break
                        end
                    end
                end
                if spec == nil then
                    return nil
                end
                local info = spec.info
                return info.link or key, "Armor", "Leather", info.equipLoc, 0, info.classID, info.subclassID
            end,
            GetItemStats = function(link)
                local key = type(link) == "string" and link or tostring(link)
                local spec
                for _, s in pairs(items) do
                    if type(s) == "table" and type(s.info) == "table" and s.info.link == key then
                        spec = s
                        break
                    end
                end
                if spec == nil then
                    for k, v in pairs(items) do
                        if tostring(k) == key and type(v) == "table" and type(v.info) == "table" then
                            spec = v
                            break
                        end
                    end
                end
                if spec == nil then
                    return nil
                end
                return spec.stats
            end,
            GetItemSpell = function() return nil end,
        }

        withVerified("HUNTER", function()
            handler(tooltip, { id = 2001, guid = "g", hyperlink = "[Battleforge Cloak of the Monkey]" })
            local foundMehlo = string.find(added[1].text or "", "Mehlo: upgrade", 1, true)
            assert_eq(foundMehlo ~= nil, true,
                "fallback hyperlink line starts with Mehlo: upgrade, got "
                .. tostring(added[1].text))
            assert_eq(added[1].g > added[1].r, true, "and the line is green")
        end)
    end)
    ns.db = nil
end

-- An unrecorded entry is named by its full name, first name plus
-- surname, so siblings that share the first name stay apart. An empty
-- surname leaves the first name alone.

function tests.EmptyMessageUnrecordedShowsFullName(_, assert_eq)
    assert_eq(UI.EmptyMessage({ unrecorded = true, record = { name = "Mehl", surname = "Om" } }),
        "Not recorded yet.\nLog in on Mehl Om.", "the surname Om is shown")
    assert_eq(UI.EmptyMessage({ unrecorded = true, record = { name = "Mehl", surname = "Oa" } }),
        "Not recorded yet.\nLog in on Mehl Oa.", "the surname Oa is shown")
    assert_eq(UI.EmptyMessage({ unrecorded = true, record = { name = "Mehl", surname = "" } }),
        "Not recorded yet.\nLog in on Mehl.", "an empty surname adds nothing")
end

return tests