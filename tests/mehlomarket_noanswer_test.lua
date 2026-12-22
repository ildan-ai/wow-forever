local _ = ...

-- Mehlo Gear's global MehloGear_UpgradeVerdict may answer with two
-- values: answer, status. status "none" means Gear is on, judges this
-- kind of item, and has no answer; Market then replaces its own advice
-- line with one grey "no clear answer" line. These tests are written
-- against that contract before the source follows it: the replacement
-- cases fail on today's source and pass once it lands.

-- Part one drives Tooltip.MarketLines directly, in its own namespace,
-- the way mehlomarket_gear_wins_test.lua loads the addon.

local savedCreateFrame = _G.CreateFrame
local savedEnum = _G.Enum
_G.CreateFrame = function()
    return {
        RegisterEvent = function() end,
        SetScript = function() end,
    }
end
_G.Enum = nil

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

local Tooltip = marketNs.Tooltip
assert(type(Tooltip) == "table", "Data.lua did not define ns.Tooltip")

local NOW = 100000
local NOANSWER_TEXT = "Mehlo: no clear answer, compare before you sell"
local NOANSWER_COLOR = { r = 0.6, g = 0.6, b = 0.6 }

-- A chest with a vendor price, a fresh listing and every disenchant
-- material priced: the full block.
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

-- The same prices minus the chest's own listing and every enchanter:
-- only the vendor price is known, so the advice can only say
-- "sell to vendor".
local function vendorOnlyDB(now)
    local db = pricedDB(now)
    db.prices[2589] = nil
    db.enchanters = nil
    return db
end

local function chestInfo(overrides)
    local info = {
        quality = 2, itemLevel = 30, equipLoc = "INVTYPE_CHEST", vendor = 50,
    }
    if overrides then
        for key, value in pairs(overrides) do
            info[key] = value
        end
    end
    return info
end

-- Compares two line tables on every field the tooltip renders.
local function sameLine(a, b)
    return a.text == b.text and a.r == b.r and a.g == b.g and a.b == b.b
        and a.left == b.left and a.right == b.right
end

local function sameLines(a, b)
    if #a ~= #b then return false end
    for i = 1, #a do
        if not sameLine(a[i], b[i]) then return false end
    end
    return true
end

local function startsMehlo(line)
    return string.sub(line.text, 1, 7) == "Mehlo: "
end

local function hasAdvice(lines, needle)
    for _, line in ipairs(lines) do
        if startsMehlo(line) and string.find(line.text, needle, 1, true) then
            return true
        end
    end
    return false
end

local function noAnswerCount(lines)
    local count = 0
    for _, line in ipairs(lines) do
        if line.text == NOANSWER_TEXT then
            count = count + 1
        end
    end
    return count
end

-- The baseline call, gearNoAnswer absent, for one fixture.
local function baselineLines(db, guid, info, opts)
    local options = { bind = "unbound" }
    if opts then
        for key, value in pairs(opts) do
            options[key] = value
        end
    end
    return Tooltip.MarketLines(db, 2589, info, NOW, guid, nil, nil, options)
end

-- Today's advice line lifted out of a baseline block, so a test can
-- assert which advice the fixture produces before replacing it.
local function adviceText(lines)
    for _, line in ipairs(lines) do
        if startsMehlo(line) and line.text ~= NOANSWER_TEXT then
            return line.text
        end
    end
    return nil
end

-- The expected block when the advice line is replaced by exactly one
-- grey no-answer line: every other line identical, in order.
local function expectedReplacement(baseline)
    local expected = {}
    local replaced = false
    for _, line in ipairs(baseline) do
        if not replaced and startsMehlo(line) and line.text ~= NOANSWER_TEXT then
            expected[#expected + 1] = {
                text = NOANSWER_TEXT,
                r = NOANSWER_COLOR.r, g = NOANSWER_COLOR.g, b = NOANSWER_COLOR.b,
            }
            replaced = true
        else
            expected[#expected + 1] = line
        end
    end
    return expected, replaced
end

-- Checks the shared shape of every replacement: the baseline really
-- carried the named advice, the replaced block differs from the
-- baseline by that one line, the replacement is exactly one grey
-- no-answer line, and the price lines are untouched.
local function checkReplacement(assert_eq, baseline, with, needle)
    assert_eq(adviceText(baseline), needle,
        "the baseline block carries the " .. needle .. " advice")
    local expected, replaced = expectedReplacement(baseline)
    assert_eq(replaced, true,
        "the baseline carries an advice line to replace")
    assert_eq(noAnswerCount(with), 1,
        "exactly one no-clear-answer line shows")
    assert_eq(sameLines(with, expected), true,
        "the advice line is replaced by the grey no-answer line and every other line stays")
    local prices = {}
    for _, line in ipairs(with) do
        if line.text ~= NOANSWER_TEXT then
            prices[#prices + 1] = line.text
        end
    end
    assert_eq(#prices >= 1, true,
        "the price lines still show beside the no-answer line")
end

local tests = {}

-- Case 1, vendor: a vendor-price-only chest advises the vendor; the
-- no-answer flag swaps that advice for the grey line.
function tests.MarketLinesNoAnswerReplacesVendorAdvice(ns, assert_eq)
    local info = chestInfo()
    local baseline = baselineLines(vendorOnlyDB(NOW), nil, info)
    local with = baselineLines(vendorOnlyDB(NOW), nil, info,
        { gearNoAnswer = true })
    checkReplacement(assert_eq, baseline, with, "Mehlo: sell to vendor")
end

-- Case 1, auction: a priced unbound chest with an alt enchanter on
-- file advises the auction house; the flag swaps that advice.
function tests.MarketLinesNoAnswerReplacesAuctionAdvice(ns, assert_eq)
    local info = chestInfo()
    local baseline = baselineLines(pricedDB(NOW), nil, info)
    local with = baselineLines(pricedDB(NOW), nil, info,
        { gearNoAnswer = true })
    checkReplacement(assert_eq, baseline, with, "Mehlo: auction it")
end

-- Case 1, disenchant: the enchanter's own guid, the bind answer
-- closing the auction door, so the disenchant estimate is the best
-- advice; the flag swaps that advice.
function tests.MarketLinesNoAnswerReplacesDisenchantAdvice(ns, assert_eq)
    local info = chestInfo()
    local baseline = baselineLines(pricedDB(NOW), "guid-enchanter", info,
        { bind = "bound" })
    local with = baselineLines(pricedDB(NOW), "guid-enchanter", info,
        { bind = "bound", gearNoAnswer = true })
    checkReplacement(assert_eq, baseline, with, "Mehlo: disenchant it")
end

-- Case 2: a grey (quality 0) item keeps today's advice even with the
-- flag set: the no-answer line never stands in for junk.
function tests.MarketLinesNoAnswerKeepsAdviceForQualityZero(ns, assert_eq)
    local info = chestInfo({ quality = 0 })
    local baseline = baselineLines(pricedDB(NOW), nil, info)
    local with = baselineLines(pricedDB(NOW), nil, info,
        { gearNoAnswer = true })
    assert_eq(hasAdvice(baseline, "auction it"), true,
        "the grey item's baseline carries the auction advice")
    assert_eq(sameLines(with, baseline), true,
        "quality 0 keeps today's advice, no no-answer line appears")
    assert_eq(noAnswerCount(with), 0,
        "a grey item never shows the no-answer line")
end

-- Case 2: a quality the client has not answered yet (nil) keeps
-- today's advice.
function tests.MarketLinesNoAnswerKeepsAdviceForQualityNil(ns, assert_eq)
    local info = chestInfo()
    info.quality = nil
    local baseline = baselineLines(pricedDB(NOW), nil, info)
    local with = baselineLines(pricedDB(NOW), nil, info,
        { gearNoAnswer = true })
    assert_eq(hasAdvice(baseline, "auction it"), true,
        "the unknown-quality baseline carries the auction advice")
    assert_eq(sameLines(with, baseline), true,
        "quality nil keeps today's advice")
    assert_eq(noAnswerCount(with), 0,
        "an unknown quality never shows the no-answer line")
end

-- Case 2: an empty or missing equipLoc keeps today's advice; the
-- no-answer answer only ever replaces advice on a wearable slot.
function tests.MarketLinesNoAnswerKeepsAdviceForMissingEquipLoc(ns, assert_eq)
    -- Each case: { label, isNil }. The nil case is a flag because a nil
    -- table entry cannot be iterated with ipairs.
    for _, case in ipairs({ { label = "", isNil = false },
                            { label = "nil", isNil = true } }) do
        local info = chestInfo()
        if case.isNil then
            info.equipLoc = nil
        else
            info.equipLoc = case.label
        end
        local baseline = baselineLines(pricedDB(NOW), nil, info)
        local with = baselineLines(pricedDB(NOW), nil, info,
            { gearNoAnswer = true })
        assert_eq(hasAdvice(baseline, "auction it"), true,
            "equipLoc " .. case.label .. ": the baseline carries the auction advice")
        assert_eq(sameLines(with, baseline), true,
            "equipLoc " .. case.label .. " keeps today's advice")
        assert_eq(noAnswerCount(with), 0,
            "equipLoc " .. case.label .. " never shows the no-answer line")
    end
end

-- Case 3: a Keep verdict still wins over the no-answer flag: the
-- verdict shows its own line only, exactly as without the flag.
function tests.MarketLinesNoAnswerKeepVerdictWins(ns, assert_eq)
    local cases = {
        { kind = "keep", make = "Elixir", text = "Mehlo: use it to make Elixir" },
        { kind = "send", to = "Alt", make = "Elixir",
            text = "Mehlo: send it to Alt to make Elixir" },
        { kind = "maybe", name = "Alt", prof = "Alchemy",
            text = "Mehlo: Alt may need this for Alchemy. Open their profession window to check." },
    }
    for index, verdict in ipairs(cases) do
        local without = baselineLines(pricedDB(NOW), nil, chestInfo(),
            { keep = verdict })
        local with = baselineLines(pricedDB(NOW), nil, chestInfo(),
            { keep = verdict, gearNoAnswer = true })
        assert_eq(hasAdvice(with, cases[index].text), true,
            "case " .. index .. ": the Keep verdict line still shows")
        assert_eq(noAnswerCount(with), 0,
            "case " .. index .. ": the Keep verdict leaves no no-answer line")
        assert_eq(sameLines(with, without), true,
            "case " .. index .. ": the Keep verdict output is unchanged by the flag")
    end
end

-- Case 3: a Gear upgrade verdict still wins: no advice and no
-- no-answer line, exactly as with gearUpgrade alone.
function tests.MarketLinesNoAnswerGearUpgradeWins(ns, assert_eq)
    local baseline = baselineLines(pricedDB(NOW), nil, chestInfo())
    local upgradeOnly = baselineLines(pricedDB(NOW), nil, chestInfo(),
        { gearUpgrade = true })
    local with = baselineLines(pricedDB(NOW), nil, chestInfo(),
        { gearUpgrade = true, gearNoAnswer = true })
    assert_eq(sameLines(with, upgradeOnly), true,
        "gearUpgrade true wins over the no-answer flag: identical output")
    assert_eq(#with, #baseline - 1, "exactly the advice line went")
    for _, line in ipairs(with) do
        assert_eq(startsMehlo(line), false,
            "no Mehlo advice and no no-answer line remain")
    end
end

-- Case 3: the Market advice setting off shows neither the advice nor
-- the no-answer line.
function tests.MarketLinesNoAnswerAdviceSettingOffShowsNeither(ns, assert_eq)
    local db = pricedDB(NOW)
    db.settings.advice = false
    local baseline = baselineLines(db, nil, chestInfo())
    local with = baselineLines(db, nil, chestInfo(), { gearNoAnswer = true })
    for _, line in ipairs(with) do
        assert_eq(startsMehlo(line), false,
            "advice off: no Mehlo advice and no no-answer line appear")
    end
    assert_eq(sameLines(with, baseline), true,
        "advice off: the flag changes nothing over today's output")
end

-- Case 3: only the exact boolean true counts; every other value leaves
-- today's output standing.
function tests.MarketLinesNoAnswerNonTrueValuesChangeNothing(ns, assert_eq)
    local baseline = baselineLines(pricedDB(NOW), nil, chestInfo())
    for _, value in ipairs({ false, "none", 1, "true", 0 }) do
        local with = baselineLines(pricedDB(NOW), nil, chestInfo(),
            { gearNoAnswer = value })
        assert_eq(sameLines(with, baseline), true,
            "gearNoAnswer " .. tostring(value) .. " changes nothing")
        assert_eq(noAnswerCount(with), 0,
            "gearNoAnswer " .. tostring(value) .. " shows no no-answer line")
    end
end

-- Case 4: an item with no vendor price, no listing and no market value
-- early-returns empty today; the flag gains no line there.
function tests.MarketLinesNoAnswerAddsNoLineWithoutPrices(ns, assert_eq)
    local db = pricedDB(NOW)
    db.prices = {}
    db.enchanters = nil
    local info = chestInfo()
    info.vendor = nil
    local baseline = baselineLines(db, nil, info)
    local with = baselineLines(db, nil, info, { gearNoAnswer = true })
    assert_eq(#baseline, 0,
        "an unpriced item in an empty db shows nothing today")
    assert_eq(#with, 0,
        "the early-return path gains no no-answer line")
end

-- Case 4: a vendor-price-only item whose vendor line is switched off
-- shows nothing today; the flag gains no line there either.
function tests.MarketLinesNoAnswerAddsNoLineWhenAdviceHiddenVendorOnly(ns, assert_eq)
    local db = vendorOnlyDB(NOW)
    db.settings.vendor = false
    local info = chestInfo()
    local baseline = baselineLines(db, nil, info)
    local with = baselineLines(db, nil, info, { gearNoAnswer = true })
    assert_eq(#baseline, 0,
        "a vendor-only item with the vendor line off shows nothing today")
    assert_eq(#with, 0,
        "the hidden-advice path gains no no-answer line")
end

-- Part two drives the real Market hover handler with the real Gear
-- loaded beside it, the way mehlo_gear_market_integration_test.lua
-- does.

local F = loadfile("tests/mehlogear_fixture.lua")()
F.load()

local BOE = "Binds when equipped"
local SOULBOUND = "Soulbound"
local boeLines = { { leftText = BOE } }

local GLOBAL_NAMES = { "C_Item", "C_TooltipInfo", "UnitGUID", "GameTooltip",
    "time", "BreakUpLargeNumbers", "GetRealmName", "GetNormalizedRealmName",
    "ITEM_BIND_ON_EQUIP", "ITEM_SOULBOUND", "ITEM_ACCOUNTBOUND",
    "ITEM_BNETACCOUNTBOUND", "ITEM_BIND_TO_ACCOUNT", "ITEM_BIND_TO_BNETACCOUNT",
    "ITEM_BIND_ON_PICKUP", "MehloGear_UpgradeVerdict" }
for name in pairs(F.strings) do
    GLOBAL_NAMES[#GLOBAL_NAMES + 1] = name
end

-- Save MehloGear_UpgradeVerdict before loading files, so loading
-- Tooltip.lua does not overwrite a value another test set. The real
-- function stays in a local and each case re-installs it.
local savedGlobalVerdict = _G.MehloGear_UpgradeVerdict
_G.MehloGear_UpgradeVerdict = nil

local savedCreateFrame2 = _G.CreateFrame
local savedEnum2 = _G.Enum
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

local marketNs2 = {}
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
    chunk("MehloMarket", marketNs2)
end
do
    local scannerFrame = _G.CreateFrame
    _G.CreateFrame = function()
        return { RegisterEvent = function() end, SetScript = function() end }
    end
    local chunk = loadfile("MehloMarket/Settings.lua")
    assert(chunk, "cannot load MehloMarket/Settings.lua")
    chunk("MehloMarket", marketNs2)
    _G.CreateFrame = scannerFrame
end
_G.CreateFrame = savedCreateFrame2
_G.Enum = savedEnum2

local MarketTooltip = marketNs2.Tooltip
assert(type(MarketTooltip) == "table", "Market did not define ns.Tooltip")

local realUpgradeVerdict = _G.MehloGear_UpgradeVerdict
_G.MehloGear_UpgradeVerdict = savedGlobalVerdict

local items = {
    ["[Cand]"] = { stats = {
        ["ITEM_MOD_AGILITY_SHORT"] = 50,
        ["ITEM_MOD_STAMINA_SHORT"] = 20,
        ["RESISTANCE0_NAME"] = 300,
    } },
}

-- Chest spec: a mail chest (class 4, subclass 3) with a level 30
-- requirement; fields override per case, including quality.
local function chestSpec(fields)
    local spec = {
        itemID = 2589, link = "[Cand]",
        minLevel = 30, equipLoc = "INVTYPE_CHEST",
        classID = 4, subclassID = 3,
        quality = 2,
    }
    for key, value in pairs(fields or {}) do
        spec[key] = value
    end
    return spec
end

local ME_GUID = "Player-6925-03EC2B3B"

local function record(guid, class, level, slots, fields)
    local r = F.record(class, level, slots, fields or {})
    r.guid = guid
    return r
end

local function gearDB(meSlots, settings)
    local me = record(ME_GUID, "HUNTER", 40, meSlots,
        { name = "Main", surname = "One", faction = "Alliance" })
    return {
        version = 1,
        characters = { [ME_GUID] = me },
        settings = settings or {},
    }
end

local function pricedDB2(now)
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

-- One shared world: every global both addons read is saved, replaced,
-- and restored after a pcall, in every path.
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
                local raw = api.GetTooltipLines(link)
                if raw == nil then return nil end
                local out = {}
                for i = 1, #raw do
                    out[#out + 1] = { leftText = raw[i].left, rightText = raw[i].right }
                end
                return { lines = out }
            end,
        }

        _G.C_Item = {
            GetItemInfo = function()
                -- Positions: 1=name, 2=link, 3=quality, 4=itemLevel,
                -- 5=minLevel, 9=equipLoc, 11=sellPrice.
                return "Cand", spec.link, spec.quality, 30, spec.minLevel,
                    nil, nil, nil, spec.equipLoc, nil, 50
            end,
            GetItemInfoInstant = function()
                return spec.itemID, "Armor", "Cloth", spec.equipLoc,
                    nil, spec.classID, spec.subclassID
            end,
            GetItemStats = function(link) return api.GetItemStats(link) end,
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

local hoverData = { id = 2589, hyperlink = "[Cand]", lines = boeLines }

-- Calls Market's OnItemTooltip and records every AddLine and
-- AddDoubleLine call with all their arguments, colors included.
local function hover()
    _G._tooltipCalls = {}
    MarketTooltip.OnItemTooltip(_G.GameTooltip, hoverData)
    local calls = _G._tooltipCalls
    _G._tooltipCalls = nil
    return type(calls) == "table" and calls or {}
end

-- Every string argument of every call, in order.
local function texts(calls)
    local out = {}
    for _, call in ipairs(calls) do
        for _, arg in ipairs(call.args) do
            if type(arg) == "string" then
                out[#out + 1] = arg
            end
        end
    end
    return out
end

-- Compares two recorded call lists on the kind and every argument.
local function sameCalls(a, b)
    if #a ~= #b then return false end
    for i = 1, #a do
        if a[i].kind ~= b[i].kind then return false end
        if #a[i].args ~= #b[i].args then return false end
        for j = 1, #a[i].args do
            if a[i].args[j] ~= b[i].args[j] then return false end
        end
    end
    return true
end

local function has(list, needle)
    for _, text in ipairs(list) do
        if string.find(text, needle, 1, true) then return true end
    end
    return false
end

-- The golden block for one spec: the same hover with the verdict
-- function set to nil, so Gear contributes nothing. Asserts the golden
-- really carries an advice line and a price line.
local function buildGolden(spec)
    local ok, err = pcall(function()
        _G.MehloGear_UpgradeVerdict = nil
        marketNs2.db = pricedDB2(100000)
        gearNs.db = nil
        local golden = hover()
        assert(type(golden) == "table", "golden must be a table")
        local found = texts(golden)
        local hasAdvice = false
        local hasPrice = false
        for _, text in ipairs(found) do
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
    marketNs2.db = nil
    gearNs.db = nil
    if not ok then
        error(err, 0)
    end
    return err
end

-- Runs fn with Gear.Judge stubbed to answer nothing, restored in every
-- path.
local function withJudgeNil(fn)
    local savedJudge = Gear.Judge
    Gear.Judge = function() return nil end
    local ok, err = pcall(fn)
    Gear.Judge = savedJudge
    if not ok then
        error(err, 0)
    end
end

-- The golden block with today's advice line replaced by the grey
-- no-answer AddLine call at the same position.
local function expectedNoAnswerBlock(golden)
    local expected = {}
    local replaced = false
    for _, call in ipairs(golden) do
        local first = type(call.args[1]) == "string" and call.args[1] or ""
        if not replaced and string.sub(first, 1, 7) == "Mehlo: " then
            expected[#expected + 1] = { kind = "AddLine",
                args = { NOANSWER_TEXT, 0.6, 0.6, 0.6, true } }
            replaced = true
        else
            expected[#expected + 1] = call
        end
    end
    return expected, replaced
end

-- Shared checks for one no-answer hover: exactly one grey no-answer
-- line, none of the three advice texts, and every other call where the
-- golden had it.
local function checkNoAnswerHover(assert_eq, golden, result, label)
    local expected, replaced = expectedNoAnswerBlock(golden)
    assert_eq(replaced, true,
        label .. ": the golden carries an advice line to replace")
    assert_eq(sameCalls(result, expected), true,
        label .. ": the advice line is replaced by the grey no-answer line, every other line identical")
    local found = texts(result)
    assert_eq(has(found, "no clear answer, compare before you sell"), true,
        label .. ": the grey no-clear-answer line shows")
    assert_eq(has(found, "sell to vendor"), false,
        label .. ": no sell-to-vendor advice remains")
    assert_eq(has(found, "auction it"), false,
        label .. ": no auction advice remains")
    assert_eq(has(found, "disenchant it"), false,
        label .. ": no disenchant advice remains")
    local count = 0
    for _, text in ipairs(found) do
        if text == NOANSWER_TEXT then
            count = count + 1
        end
    end
    assert_eq(count, 1, label .. ": exactly one no-answer line shows")
    for _, call in ipairs(result) do
        if call.args[1] == NOANSWER_TEXT then
            assert_eq(call.args[2] == 0.6 and call.args[3] == 0.6
                and call.args[4] == 0.6 and call.args[5] == true, true,
                label .. ": the no-answer line is the module's grey")
        end
    end
end

-- Shared check that one hover equals the golden exactly and carries
-- the advice text.
local function checkGoldenHover(assert_eq, golden, result, label, needle)
    assert_eq(#result, #golden, label .. ": same number of lines as without Gear")
    assert_eq(sameCalls(result, golden), true,
        label .. ": every line matches the golden exactly")
    if needle then
        assert_eq(has(texts(result), needle), true,
            label .. ": today's advice still shows")
    end
end

-- (a) A verified hunter with Gear's judge answering nothing for the
--     chest: the grey no-answer line replaces the advice.
function tests.HandlerNoAnswerFromRealGearReplacesAdvice(ns, assert_eq)
    withWorld(chestSpec(), function()
        local golden = buildGolden(chestSpec())
        F.withVerified(Gear, "HUNTER", function()
            gearNs.db = gearDB(nil)
            marketNs2.db = pricedDB2(100000)
            _G.MehloGear_UpgradeVerdict = realUpgradeVerdict
            withJudgeNil(function()
                local result = hover()
                checkNoAnswerHover(assert_eq, golden, result,
                    "Gear answering none")
            end)
            gearNs.db = nil
            marketNs2.db = nil
        end)
    end)
end

-- (a, handler level) A stub global answering nil, "none" drives the
-- same replacement without any Gear-side code: the handler itself must
-- read the second value.
function tests.HandlerNoAnswerStubGlobalReplacesAdvice(ns, assert_eq)
    withWorld(chestSpec(), function()
        local golden = buildGolden(chestSpec())
        marketNs2.db = pricedDB2(100000)
        _G.MehloGear_UpgradeVerdict = function() return nil, "none" end
        local result = hover()
        checkNoAnswerHover(assert_eq, golden, result,
            "a nil, \"none\" stub")
        marketNs2.db = nil
    end)
end

-- The no-answer status counts only for a slot an answer could fill: an
-- empty equipLoc keeps today's advice.
function tests.HandlerNoAnswerSkipsEmptyEquipLoc(ns, assert_eq)
    local spec = chestSpec({ equipLoc = "" })
    withWorld(spec, function()
        local golden = buildGolden(spec)
        marketNs2.db = pricedDB2(100000)
        _G.MehloGear_UpgradeVerdict = function() return nil, "none" end
        local result = hover()
        checkGoldenHover(assert_eq, golden, result,
            "an empty equipLoc with status none", "Mehlo: auction it")
        marketNs2.db = nil
    end)
end

-- (b) The Gear tooltipLine setting off: Gear answers nothing (one
--     value), so today's advice shows.
function tests.HandlerGearTooltipLineOffKeepsAdvice(ns, assert_eq)
    withWorld(chestSpec(), function()
        local golden = buildGolden(chestSpec())
        F.withVerified(Gear, "HUNTER", function()
            gearNs.db = gearDB(nil, { tooltipLine = false })
            marketNs2.db = pricedDB2(100000)
            _G.MehloGear_UpgradeVerdict = realUpgradeVerdict
            local result = hover()
            checkGoldenHover(assert_eq, golden, result,
                "tooltipLine off", "Mehlo: auction it")
            gearNs.db = nil
            marketNs2.db = nil
        end)
    end)
end

-- (c) Gear missing entirely (the global nil): today's advice shows.
function tests.HandlerMissingGearKeepsAdvice(ns, assert_eq)
    withWorld(chestSpec(), function()
        local golden = buildGolden(chestSpec())
        marketNs2.db = pricedDB2(100000)
        _G.MehloGear_UpgradeVerdict = nil
        local result = hover()
        checkGoldenHover(assert_eq, golden, result,
            "Gear missing", "Mehlo: auction it")
        marketNs2.db = nil
    end)
end

-- (d) An old Gear that answers with one value (nil only): today's
--     advice shows.
function tests.HandlerOldGearOneValueKeepsAdvice(ns, assert_eq)
    withWorld(chestSpec(), function()
        local golden = buildGolden(chestSpec())
        marketNs2.db = pricedDB2(100000)
        _G.MehloGear_UpgradeVerdict = function() return nil end
        local result = hover()
        checkGoldenHover(assert_eq, golden, result,
            "one-value Gear", "Mehlo: auction it")
        marketNs2.db = nil
    end)
end

-- (e) A Gear global that raises: today's advice shows.
function tests.HandlerErroredVerdictKeepsAdvice(ns, assert_eq)
    withWorld(chestSpec(), function()
        local golden = buildGolden(chestSpec())
        marketNs2.db = pricedDB2(100000)
        _G.MehloGear_UpgradeVerdict = function() error("boom") end
        local result = hover()
        checkGoldenHover(assert_eq, golden, result,
            "a raising Gear global", "Mehlo: auction it")
        marketNs2.db = nil
    end)
end

-- (f) A status other than "none" (nil, "other"): today's advice shows.
function tests.HandlerOtherStatusKeepsAdvice(ns, assert_eq)
    withWorld(chestSpec(), function()
        local golden = buildGolden(chestSpec())
        marketNs2.db = pricedDB2(100000)
        _G.MehloGear_UpgradeVerdict = function() return nil, "other" end
        local result = hover()
        checkGoldenHover(assert_eq, golden, result,
            "status \"other\"", "Mehlo: auction it")
        marketNs2.db = nil
    end)
end

-- (g) An upgrade answer that carries a status: the upgrade path is
--     unchanged, no advice and no no-answer line.
function tests.HandlerUpgradeWithStatusNoneShowsNoAdvice(ns, assert_eq)
    withWorld(chestSpec(), function()
        local golden = buildGolden(chestSpec())
        marketNs2.db = pricedDB2(100000)
        _G.MehloGear_UpgradeVerdict = function() return "upgrade", "none" end
        local result = hover()
        local expected = {}
        local removed = false
        for _, call in ipairs(golden) do
            local first = type(call.args[1]) == "string" and call.args[1] or ""
            if not removed and string.sub(first, 1, 7) == "Mehlo: " then
                removed = true
            else
                expected[#expected + 1] = call
            end
        end
        assert_eq(removed, true, "the golden carries the advice call")
        assert_eq(sameCalls(result, expected), true,
            "the upgrade path drops exactly the advice call, unchanged by the status")
        assert_eq(has(texts(result), "no clear answer"), false,
            "an upgrade shows no no-answer line")
        marketNs2.db = nil
    end)
end

-- (h) A grey (quality 0) chest the real Gear answers none for: the
--     quality gate keeps today's advice.
function tests.HandlerQualityZeroGreyItemKeepsAdvice(ns, assert_eq)
    local spec = chestSpec({ quality = 0 })
    withWorld(spec, function()
        local golden = buildGolden(spec)
        F.withVerified(Gear, "HUNTER", function()
            gearNs.db = gearDB(nil)
            marketNs2.db = pricedDB2(100000)
            _G.MehloGear_UpgradeVerdict = realUpgradeVerdict
            withJudgeNil(function()
                local result = hover()
                checkGoldenHover(assert_eq, golden, result,
                    "a quality 0 chest", "Mehlo: auction it")
            end)
            gearNs.db = nil
            marketNs2.db = nil
        end)
    end)
end

-- (i) Kinds the contract excludes: bags, quivers, shirts, tabards,
--     relics, profession tools and fishing poles keep today's advice
--     and never show the no-answer line. Each is compared against the
--     same hover with the Gear global removed: identical lines.
function tests.HandlerExcludedKindsNeverShowNoAnswer(ns, assert_eq)
    local excluded = {
        { label = "a bag", equipLoc = "INVTYPE_BAG",
            classID = 1, subclassID = nil },
        { label = "a quiver", equipLoc = "INVTYPE_QUIVER",
            classID = 1, subclassID = 2 },
        { label = "a shirt", equipLoc = "INVTYPE_BODY",
            classID = 4, subclassID = 0 },
        { label = "a tabard", equipLoc = "INVTYPE_TABARD",
            classID = 4, subclassID = 0 },
        { label = "a relic", equipLoc = "INVTYPE_RELIC",
            classID = 4, subclassID = 7 },
        { label = "a Mining Pick", equipLoc = "INVTYPE_2HWEAPON",
            classID = 2, subclassID = 14 },
        { label = "a Fishing Pole", equipLoc = "INVTYPE_2HWEAPON",
            classID = 2, subclassID = 20 },
    }
    for index, kind in ipairs(excluded) do
        local spec = chestSpec({
            equipLoc = kind.equipLoc,
            classID = kind.classID,
            subclassID = kind.subclassID,
        })
        withWorld(spec, function()
            local golden = buildGolden(spec)
            F.withVerified(Gear, "HUNTER", function()
                gearNs.db = gearDB(nil)
                marketNs2.db = pricedDB2(100000)
                _G.MehloGear_UpgradeVerdict = realUpgradeVerdict
                local result = hover()
                checkGoldenHover(assert_eq, golden, result,
                    "case " .. index .. " (" .. kind.label .. ")",
                    "Mehlo: auction it")
                assert_eq(has(texts(result), "no clear answer"), false,
                    kind.label .. " never shows the no-answer line")
                gearNs.db = nil
                marketNs2.db = nil
            end)
        end)
    end
end

return tests