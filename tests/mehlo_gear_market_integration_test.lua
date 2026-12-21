local _ = ...

-- Integration test that loads the real MehloGear and real MehloMarket
-- files together and verifies the tooltip interaction: when Gear says
-- upgrade, Market's advice line steps aside but every other line stays.

local F = loadfile("tests/mehlogear_fixture.lua")()
F.load()

-- The stat keys the fixture writes lines from.
local S = {
    STR = "ITEM_MOD_STRENGTH_SHORT",
    AGI = "ITEM_MOD_AGILITY_SHORT",
    STA = "ITEM_MOD_STAMINA_SHORT",
    ARMOR = "RESISTANCE0_NAME",
}

local BOE = "Binds when equipped"
local SOULBOUND = "Soulbound"
local boeLines = { { leftText = BOE } }

-- Every global string the judge and market read from the fixture.
local GLOBAL_NAMES = { "C_Item", "C_TooltipInfo", "UnitGUID", "GameTooltip",
    "time", "BreakUpLargeNumbers", "GetRealmName", "GetNormalizedRealmName",
    "ITEM_BIND_ON_EQUIP", "ITEM_SOULBOUND", "ITEM_ACCOUNTBOUND",
    "ITEM_BNETACCOUNTBOUND", "ITEM_BIND_TO_ACCOUNT", "ITEM_BIND_TO_BNETACCOUNT",
    "ITEM_BIND_ON_PICKUP", "MehloGear_UpgradeVerdict" }
for name in pairs(F.strings) do
    GLOBAL_NAMES[#GLOBAL_NAMES + 1] = name
end

-- Save MehloGear_UpgradeVerdict before loading files, so loading
-- Tooltip.lua does not overwrite a value another test set.  The real
-- function stays in a local and each case re-installs it.
local savedGlobalVerdict = _G.MehloGear_UpgradeVerdict
_G.MehloGear_UpgradeVerdict = nil

-- Load MehloGear -------------------------------------------------------

local savedCreateFrame = _G.CreateFrame
local savedEnum = _G.Enum
_G.CreateFrame = function()
    return {
        RegisterEvent = function() end,
        SetScript = function() end,
    }
end
_G.Enum = nil

local gearNs = {}
for _, file in ipairs({ "Data.lua", "Weights.lua", "Judge.lua", "Scan.lua", "Tooltip.lua" }) do
    local chunk = loadfile("MehloGear/" .. file)
    assert(chunk, "cannot load MehloGear/" .. file)
    chunk("MehloGear", gearNs)
end
local Gear = gearNs.Gear
local GearTooltip = gearNs.Tooltip

-- Load MehloMarket -----------------------------------------------------

local marketNs = {}
for _, file in ipairs({
    "MehloMarket/Data.lua",
    "MehloMarket/Keep.lua",
    "MehloMarket/Paths.lua",
    "MehloMarket/Disenchant.lua",
    "MehloMarket/Scan.lua",
    "MehloMarket/Tooltip.lua",
}) do
    local chunk = loadfile(file)
    assert(chunk, "cannot load " .. file)
    chunk("MehloMarket", marketNs)
end
-- Settings.lua wires its own frame; a stub of its own keeps the
-- scanner's captured handler the one other tests fire.
do
    local scannerFrame = _G.CreateFrame
    _G.CreateFrame = function()
        return { RegisterEvent = function() end, SetScript = function() end }
    end
    local chunk = loadfile("MehloMarket/Settings.lua")
    assert(chunk, "cannot load MehloMarket/Settings.lua")
    chunk("MehloMarket", marketNs)
    _G.CreateFrame = scannerFrame
end
_G.CreateFrame = savedCreateFrame
_G.Enum = savedEnum

local MarketTooltip = marketNs.Tooltip
assert(type(MarketTooltip) == "table", "Market did not define ns.Tooltip")

-- Restore the saved MehloGear_UpgradeVerdict so other test files see
-- whatever they set; the real function is kept in a local for each case.
local realUpgradeVerdict = _G.MehloGear_UpgradeVerdict
_G.MehloGear_UpgradeVerdict = savedGlobalVerdict

-- Items shared by all cases.

local items = {
    ["[Worn]"] = { stats = { [S.AGI] = 5, [S.STA] = 5, [S.ARMOR] = 40 } },
    ["[Cand]"] = { stats = { [S.AGI] = 50, [S.STA] = 20, [S.ARMOR] = 300 } },
    ["[WornBetter]"] = { stats = { [S.AGI] = 500, [S.STA] = 100, [S.ARMOR] = 900 } },
}

local maceItems = {
    ["[Worn]"] = { stats = { [S.STR] = 5 }, speed = 2.0 },
    ["[Cand]"] = { stats = { [S.STR] = 5 }, speed = 2.0 },
}

-- Chest spec: a mail chest (class 4, subclass 3) with a level 30 requirement.
local function chestSpec(fields)
    local spec = {
        itemID = 2589, link = "[Cand]",
        minLevel = 30, equipLoc = "INVTYPE_CHEST",
        classID = 4, subclassID = 3,
    }
    for key, value in pairs(fields or {}) do
        spec[key] = value
    end
    return spec
end

local ME_GUID = "Player-6925-03EC2B3B"
local ALT_GUID = "Player-6925-0000000A"

-- Record with the identity fields Gear reads.
local function record(guid, class, level, slots, fields)
    local r = F.record(class, level, slots, fields or {})
    r.guid = guid
    return r
end

-- Gear database for a hunter with an empty chest (own upgrade) or with
-- [WornBetter] in slot 5 (own not) and an optional alt.
local function gearDB(meSlots, altOpts)
    local me = record(ME_GUID, "HUNTER", 40, meSlots,
        { name = "Main", surname = "One", faction = "Alliance" })
    local chars = { [ME_GUID] = me }
    if altOpts then
        local alt = record(ALT_GUID, "HUNTER", altOpts.level or 40, altOpts.slots,
            { name = altOpts.name or "Aldo", surname = altOpts.surname or "Wren",
              faction = altOpts.faction or "Alliance" })
        chars[ALT_GUID] = alt
    end
    return { version = 1, characters = chars, settings = {} }
end

-- Market database: priced as the gear wins test uses.
local function pricedDB(now)
    return {
        version = 1,
        prices = {
            [2589] = { unit = 200, seen = now - 7200, auctions = 3 },
            [11083] = { unit = 40, seen = now - 60, auctions = 2 },
            [11082] = { unit = 150, seen = now - 60, auctions = 1 },
            [11084] = { unit = 900, seen = now - 60, auctions = 1 },
        },
        enchanters = { ["guid-enchanter"] = 225 },
        settings = { vendor = true },
    }
end

-- Build one shared world for every test: all the globals both addons
-- read are saved, replaced, and restored after a pcall.
local function withWorld(spec, fn)
    local saved = {}
    for _, name in ipairs(GLOBAL_NAMES) do
        saved[name] = _G[name]
    end
    local api = F.api(items)
    local ok, err = pcall(function()
        _G.UnitGUID = function() return ME_GUID end
        _G.GetRealmName = function() return "" end
        _G.GetNormalizedRealmName = function() return "" end
        _G.time = function() return 100000 end
        _G.ITEM_BIND_ON_EQUIP = BOE
        _G.ITEM_SOULBOUND = SOULBOUND
        _G.BreakUpLargeNumbers = function(n) return "N" .. n end

        _G.C_TooltipInfo = {
            GetHyperlink = function(link)
                if spec.noLines then return nil end
                local raw = api.GetTooltipLines(link)
                if raw == nil then return nil end
                local out = {}
                for i = 1, #raw do
                    out[#out + 1] = {
                        leftText = raw[i].left,
                        rightText = raw[i].right,
                        leftColor = spec.itemColor or nil,
                    }
                end
                return { lines = out }
            end,
        }

        _G.C_Item = {
            GetItemInfo = function()
                -- Positions: 1=name, 2=link, 3=quality, 4=itemLevel,
                -- 5=minLevel, 9=equipLoc, 11=sellPrice.
                return "Cand", spec.link, 2, 30, spec.minLevel,
                    nil, nil, nil, spec.equipLoc, nil, 50
            end,
            GetItemInfoInstant = function()
                return spec.itemID, "Armor", "Cloth", spec.equipLoc,
                    nil, spec.classID, spec.subclassID
            end,
            GetItemStats = spec.badStats
                and function() error("boom") end
                or function(link) return api.GetItemStats(link) end,
            GetItemSpell = function(link) return api.GetItemSpell(link) end,
            GetItemLinkByGUID = function() return nil end,
        }

        for name in pairs(F.strings) do
            _G[name] = F.strings[name]
        end

        _G.GameTooltip = {
            AddLine = function(_, ...)
                local calls = _G._tooltipCalls
                if type(calls) == "table" then
                    calls[#calls + 1] = { kind = "AddLine", args = { ... } }
                end
            end,
            AddDoubleLine = function(_, ...)
                local calls = _G._tooltipCalls
                if type(calls) == "table" then
                    calls[#calls + 1] = { kind = "AddDoubleLine", args = { ... } }
                end
            end,
            GetOwner = function() return nil end,
        }

        fn(spec)
    end)
    for _, name in ipairs(GLOBAL_NAMES) do
        _G[name] = saved[name]
    end
    _G._tooltipCalls = nil
    if not ok then
        error(err, 0)
    end
end

-- Hover data: item 2589, same id Market prices and Gear reads.
local hoverData = { id = 2589, hyperlink = "[Cand]", lines = boeLines }

-- Calls Market's OnItemTooltip and returns every string argument
-- recorded, in order.
local function hover()
    _G._tooltipCalls = {}
    MarketTooltip.OnItemTooltip(_G.GameTooltip, hoverData)
    local calls = _G._tooltipCalls
    _G._tooltipCalls = nil
    local out = {}
    if type(calls) == "table" then
        for _, call in ipairs(calls) do
            for _, arg in ipairs(call.args) do
                if type(arg) == "string" then
                    out[#out + 1] = arg
                end
            end
        end
    end
    return out
end

-- Helper to build the "Market alone" golden by running hover with the
-- verdict function set to nil.
local function buildGolden(spec)
    local ok, err = pcall(function()
        _G.MehloGear_UpgradeVerdict = nil
        marketNs.db = pricedDB(100000)
        gearNs.db = nil
        local golden = hover()
        assert(type(golden) == "table", "golden must be a table")
        local hasAdvice = false
        local hasPrice = false
        for _, text in ipairs(golden) do
            if string.sub(text, 1, 7) == "Mehlo: " then
                hasAdvice = true
            end
            if string.find(text, "Lowest buyout", 1, true) then
                hasPrice = true
            end
        end
        assert(hasAdvice, "golden must contain a Mehlo: advice line")
        assert(hasPrice, "golden must contain a price line")
        return golden
    end)
    marketNs.db = nil
    gearNs.db = nil
    if not ok then
        error(err, 0)
    end
    return err
end



local tests = {}

-- (a) A verified hunter with an empty chest slot sees own "upgrade":
--     the advice line is removed but every other line stays.
function tests.GearUpgradeRemovesMarketAdviceButKeepsPriceLines(ns, assert_eq)
    withWorld(chestSpec(), function()
        local golden = buildGolden(chestSpec())
        F.withVerified(Gear, "HUNTER", function()
            gearNs.db = gearDB(nil)
            marketNs.db = pricedDB(100000)
            _G.MehloGear_UpgradeVerdict = realUpgradeVerdict
            local result = hover()
            local adviceIdx = nil
            for i = 1, #golden do
                if string.sub(golden[i], 1, 7) == "Mehlo: " then
                    adviceIdx = i
                    break
                end
            end
            assert(adviceIdx ~= nil, "the golden must carry a Mehlo: advice line")
            local removed = golden[adviceIdx]
            assert_eq(string.sub(removed, 1, 14), "Mehlo: auction",
                "the advice line starts with Mehlo: auction")
            local expectedCount = #golden - 1
            local expected = {}
            local idx = 1
            for i = 1, #golden do
                if i ~= adviceIdx then
                    expected[idx] = golden[i]
                    idx = idx + 1
                end
            end
            assert_eq(#result, expectedCount, "length matches expected")
            for i = 1, expectedCount do
                assert_eq(result[i], expected[i],
                    "element " .. i .. " matches the golden minus the advice line")
            end
            gearNs.db = nil
            marketNs.db = nil
        end)
    end)
end

-- (b) A one-hand mace the hunter cannot equip: Market's lines stay
--     exactly as they are without Gear.
function tests.ClassThatCannotEquipKeepsMarketAdvice(ns, assert_eq)
    local maceSpec = {
        itemID = 2589, link = "[Cand]",
        minLevel = 30, equipLoc = "INVTYPE_WEAPONMAINHAND",
        classID = 2, subclassID = 4, noLines = true,
    }
    local savedItems = items
    local ok, err = pcall(function()
        items = maceItems
        withWorld(maceSpec, function()
            F.withVerified(Gear, "HUNTER", function()
                local golden = buildGolden(maceSpec)
                gearNs.db = gearDB(nil)
                marketNs.db = pricedDB(100000)
                _G.MehloGear_UpgradeVerdict = realUpgradeVerdict
                local result = hover()
                assert_eq(#result, #golden, "same number of lines without gear change")
                for i = 1, #golden do
                    assert_eq(result[i], golden[i],
                        "element " .. i .. " matches the golden exactly")
                end
                gearNs.db = nil
                marketNs.db = nil
            end)
        end)
    end)
    items = savedItems
    assert(ok, err)
end

-- (c) A class switched off inside the test: Gear judges the chest kind and
--     has no answer for an unverified class, so Market says "no clear
--     answer" in place of its advice.  HUNTER is switched off inside the test.
function tests.UnverifiedClassShowsNoClearAnswer(ns, assert_eq)
    F.withUnverified(Gear, "HUNTER", function()
        withWorld(chestSpec(), function()
            local golden = buildGolden(chestSpec())
            gearNs.db = gearDB(nil)
            marketNs.db = pricedDB(100000)
            _G.MehloGear_UpgradeVerdict = realUpgradeVerdict
            local result = hover()
            assert_eq(#result, #golden, "same number of lines as the golden")
            local expected = {}
            local replaced = 0
            for i = 1, #golden do
                if golden[i] == "Mehlo: auction it" then
                    expected[i] = "Mehlo: no clear answer, compare before you sell"
                    replaced = replaced + 1
                else
                    expected[i] = golden[i]
                end
            end
            assert_eq(replaced, 1,
                "exactly one element, the auction advice, was replaced")
            for i = 1, #golden do
                assert_eq(result[i], expected[i],
                    "element " .. i .. " matches the golden with the advice replaced")
            end
            gearNs.db = nil
            marketNs.db = nil
        end)
    end)
end

-- (d) The logged-in hunter wears a better chest, but an alt on the same
--     server and faction has an empty one: Gear finds one alt, and
--     Market drops the advice line.
function tests.AltOnlyUpgradeOnSameServerAndFactionRemovesMarketAdvice(ns, assert_eq)
    withWorld(chestSpec(), function()
        local golden = buildGolden(chestSpec())
        F.withVerified(Gear, "HUNTER", function()
            local meSlots = { [5] = F.slot(9000, "[WornBetter]", "INVTYPE_CHEST") }
            local db = gearDB(meSlots, { level = 40, slots = nil })
            gearNs.db = db
            marketNs.db = pricedDB(100000)
            _G.MehloGear_UpgradeVerdict = realUpgradeVerdict
            -- Verify Gear's verdicts find one alt and render the line.
            local v = GearTooltip.Verdicts("[Cand]", boeLines)
            assert_eq(type(v), "table", "verdicts returns a table")
            assert_eq(#v.alts, 1, "one alt upgrade")
            local altLine = GearTooltip.AltLine(v.alts)
            assert_eq(altLine.text, "Mehlo: upgrade for Aldo Wren (low confidence)",
                "the alt line reads the name and confidence")
            -- Market output minus the advice line.
            local result = hover()
            local adviceIdx = nil
            for i = 1, #golden do
                if string.sub(golden[i], 1, 7) == "Mehlo: " then
                    adviceIdx = i
                    break
                end
            end
            assert(adviceIdx ~= nil, "the golden must carry a Mehlo: advice line")
            local expectedCount = #golden - 1
            assert_eq(#result, expectedCount, "exactly one line removed")
            local idx = 1
            for i = 1, #golden do
                if i ~= adviceIdx then
                    assert_eq(result[idx], golden[i],
                        "element " .. idx .. " matches the golden minus the advice line")
                    idx = idx + 1
                end
            end
            gearNs.db = nil
            marketNs.db = nil
        end)
    end)
end

-- (e) Both the logged-in and alt factions are whitespace: no alt entry
--     appears, and Market keeps its advice line.
function tests.AltWithBlankFactionAddsNoAltLineAndKeepsMarketAdvice(ns, assert_eq)
    withWorld(chestSpec(), function()
        local golden = buildGolden(chestSpec())
        F.withVerified(Gear, "HUNTER", function()
            local meSlots = { [5] = F.slot(9000, "[WornBetter]", "INVTYPE_CHEST") }
            local db = gearDB(meSlots, { level = 40, slots = nil })
            db.characters[ME_GUID].faction = " "
            db.characters[ALT_GUID].faction = " "
            gearNs.db = db
            marketNs.db = pricedDB(100000)
            _G.MehloGear_UpgradeVerdict = realUpgradeVerdict
            -- Verify Gear's verdicts find no alts because of whitespace.
            local v = GearTooltip.Verdicts("[Cand]", boeLines)
            assert_eq(type(v), "table", "verdicts returns a table")
            assert_eq(#v.alts, 0, "no alt entries with whitespace factions")
            assert_eq(GearTooltip.UpgradeVerdict("[Cand]", boeLines), "not",
                "a whitespace faction gives not, not upgrade")
            -- Market output equals the golden exactly.
            local result = hover()
            assert_eq(#result, #golden, "same number of lines without gear change")
            for i = 1, #golden do
                assert_eq(result[i], golden[i],
                    "element " .. i .. " matches the golden exactly")
            end
            gearNs.db = nil
            marketNs.db = nil
        end)
    end)
end

-- (f) A future-level upgrade for the logged-in hunter: Market drops the
--     advice line but keeps the price lines, just like (a). The spec uses
--     minLevel 50 for a hunter at level 40.
function tests.OwnFutureLevelUpgradeRemovesMarketAdviceButKeepsPriceLines(ns, assert_eq)
    local spec = chestSpec({ minLevel = 50 })
    withWorld(spec, function()
        -- The golden must also use the minLevel 50 spec, because the
        -- market tooltip reads C_Item.GetItemInfo for the item name and
        -- the golden is built with buildGolden which calls hover with the
        -- same spec.
        local golden = buildGolden(chestSpec({ minLevel = 50 }))
        F.withVerified(Gear, "HUNTER", function()
            gearNs.db = gearDB(nil)
            marketNs.db = pricedDB(100000)
            _G.MehloGear_UpgradeVerdict = realUpgradeVerdict
            local result = hover()
            local adviceIdx = nil
            for i = 1, #golden do
                if string.sub(golden[i], 1, 7) == "Mehlo: " then
                    adviceIdx = i
                    break
                end
            end
            assert(adviceIdx ~= nil,
                "the golden must carry a Mehlo: advice line")
            local removed = golden[adviceIdx]
            assert_eq(string.sub(removed, 1, 14), "Mehlo: auction",
                "the advice line starts with Mehlo: auction")
            local expectedCount = #golden - 1
            local expected = {}
            local idx = 1
            for i = 1, #golden do
                if i ~= adviceIdx then
                    expected[idx] = golden[i]
                    idx = idx + 1
                end
            end
            assert_eq(#result, expectedCount,
                "length matches expected")
            for i = 1, expectedCount do
                assert_eq(result[i], expected[i],
                    "element " .. i .. " matches the golden minus the advice line")
            end
            -- Verify the upgrade verdict for the future-level item.
            assert_eq(GearTooltip.UpgradeVerdict("[Cand]", boeLines),
                "upgrade",
                "a future-level own upgrade returns upgrade")
            gearNs.db = nil
            marketNs.db = nil
        end)
    end)
end

return tests