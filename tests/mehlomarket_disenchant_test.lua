local _ = ...

-- MehloMarket loads into its own namespace, never the shared one, in
-- .toc order. Scan.lua wires its own event frame at load time, so
-- CreateFrame is stubbed the same way run.lua stubs it for MehloBags;
-- both stubs are put back after loading so the other test files see
-- the world they saved.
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

local Disenchant = marketNs.Disenchant
local Tooltip = marketNs.Tooltip
local Market = marketNs.Market
assert(type(Disenchant) == "table", "Disenchant.lua did not define ns.Disenchant")
assert(type(Tooltip) == "table", "Tooltip.lua did not define ns.Tooltip")
assert(type(Market) == "table", "Data.lua did not define ns.Market")

-- The corrected green bands, written out per item level. Each entry is
-- the ordered outcome list: dust, essence, then shard when the band has
-- one. Chances are compared with a small tolerance so the table can be
-- reordered or reweighted without brittle float equality.
local ARMOR_BANDS = {
    { levels = { 1, 15 }, outcomes = {
        { itemID = 10940, chance = 0.80, minCount = 1, maxCount = 2 },
        { itemID = 10938, chance = 0.20, minCount = 1, maxCount = 2 },
    } },
    { levels = { 16, 20 }, outcomes = {
        { itemID = 10940, chance = 0.75, minCount = 2, maxCount = 3 },
        { itemID = 10939, chance = 0.20, minCount = 1, maxCount = 2 },
        { itemID = 10978, chance = 0.05, minCount = 1, maxCount = 1 },
    } },
    { levels = { 26, 30 }, outcomes = {
        { itemID = 11083, chance = 0.75, minCount = 1, maxCount = 2 },
        { itemID = 11082, chance = 0.20, minCount = 1, maxCount = 2 },
        { itemID = 11084, chance = 0.05, minCount = 1, maxCount = 1 },
    } },
    { levels = { 41, 45 }, outcomes = {
        { itemID = 11137, chance = 0.75, minCount = 2, maxCount = 5 },
        { itemID = 11174, chance = 0.20, minCount = 1, maxCount = 2 },
        { itemID = 11177, chance = 0.05, minCount = 1, maxCount = 1 },
    } },
    { levels = { 46, 50 }, outcomes = {
        { itemID = 11176, chance = 0.75, minCount = 1, maxCount = 2 },
        { itemID = 11175, chance = 0.20, minCount = 1, maxCount = 2 },
        { itemID = 11178, chance = 0.05, minCount = 1, maxCount = 1 },
    } },
}

-- Weapons use the same materials and counts; only the chances move:
-- dust and essence trade weights, the shard keeps its sliver.
local WEAPON_BANDS = {
    { levels = { 1, 15 }, outcomes = {
        { itemID = 10940, chance = 0.20, minCount = 1, maxCount = 2 },
        { itemID = 10938, chance = 0.80, minCount = 1, maxCount = 2 },
    } },
    { levels = { 16, 20 }, outcomes = {
        { itemID = 10940, chance = 0.20, minCount = 2, maxCount = 3 },
        { itemID = 10939, chance = 0.75, minCount = 1, maxCount = 2 },
        { itemID = 10978, chance = 0.05, minCount = 1, maxCount = 1 },
    } },
    { levels = { 26, 30 }, outcomes = {
        { itemID = 11083, chance = 0.20, minCount = 1, maxCount = 2 },
        { itemID = 11082, chance = 0.75, minCount = 1, maxCount = 2 },
        { itemID = 11084, chance = 0.05, minCount = 1, maxCount = 1 },
    } },
    { levels = { 41, 45 }, outcomes = {
        { itemID = 11137, chance = 0.20, minCount = 2, maxCount = 5 },
        { itemID = 11174, chance = 0.75, minCount = 1, maxCount = 2 },
        { itemID = 11177, chance = 0.05, minCount = 1, maxCount = 1 },
    } },
    { levels = { 46, 50 }, outcomes = {
        { itemID = 11176, chance = 0.20, minCount = 1, maxCount = 2 },
        { itemID = 11175, chance = 0.75, minCount = 1, maxCount = 2 },
        { itemID = 11178, chance = 0.05, minCount = 1, maxCount = 1 },
    } },
}

-- Levels with no band must answer nothing: the table only speaks where
-- it is sure, and a silent answer beats a wrong one.
local SILENT_LEVELS = { 21, 25, 31, 35, 36, 40, 51, 55, 56, 60, 61, 65, 66, 100 }

local function close(a, b)
    return math.abs(a - b) < 1e-9
end

local function checkBands(bands, isWeapon, label, assert_eq)
    for _, band in ipairs(bands) do
        for _, level in ipairs(band.levels) do
            local outcomes = Disenchant.Outcomes(2, level, isWeapon)
            assert_eq(#outcomes, #band.outcomes,
                label .. " level " .. level .. " outcome count")
            for i, want in ipairs(band.outcomes) do
                local got = outcomes[i]
                assert_eq(got.itemID, want.itemID,
                    label .. " level " .. level .. " outcome " .. i .. " itemID")
                assert_eq(close(got.chance, want.chance), true,
                    label .. " level " .. level .. " outcome " .. i .. " chance")
                assert_eq(got.minCount, want.minCount,
                    label .. " level " .. level .. " outcome " .. i .. " minCount")
                assert_eq(got.maxCount, want.maxCount,
                    label .. " level " .. level .. " outcome " .. i .. " maxCount")
            end
        end
    end
end

local tests = {}

function tests.ArmorBandsMatchForeverRowsAtEveryEdge(ns, assert_eq)
    checkBands(ARMOR_BANDS, false, "armor", assert_eq)
end

function tests.WeaponBandsSwapChancesAtEveryEdge(ns, assert_eq)
    checkBands(WEAPON_BANDS, true, "weapon", assert_eq)
end

function tests.UnconfirmedAndOutOfRangeLevelsAnswerNothing(ns, assert_eq)
    for _, level in ipairs(SILENT_LEVELS) do
        assert_eq(#Disenchant.Outcomes(2, level, false), 0,
            "armor level " .. level .. " stays silent")
        assert_eq(#Disenchant.Outcomes(2, level, true), 0,
            "weapon level " .. level .. " stays silent")
    end
    assert_eq(#Disenchant.Outcomes(2, nil, false), 0,
        "armor with no item level stays silent")
    assert_eq(#Disenchant.Outcomes(2, nil, true), 0,
        "weapon with no item level stays silent")
end

function tests.BlueAndEpicAnswerNothing(ns, assert_eq)
    for _, level in ipairs({ 1, 20, 30, 45, 50, 60 }) do
        assert_eq(#Disenchant.Outcomes(3, level, false), 0,
            "blue level " .. level .. " stays silent")
        assert_eq(#Disenchant.Outcomes(4, level, false), 0,
            "epic level " .. level .. " stays silent")
    end
end

function tests.AnsweredBandsSumToOne(ns, assert_eq)
    for _, isWeapon in ipairs({ false, true }) do
        for _, level in ipairs({ 1, 15, 16, 20, 26, 30, 41, 45, 46, 50 }) do
            local outcomes = Disenchant.Outcomes(2, level, isWeapon)
            assert_eq(#outcomes > 0, true,
                "level " .. level .. " answers")
            local total = 0
            for _, outcome in ipairs(outcomes) do
                total = total + outcome.chance
            end
            assert_eq(close(total, 1), true,
                "chances from Outcomes sum to one at level " .. level
                .. (isWeapon and " (weapon)" or " (armor)"))
        end
    end
end

-- A small market: the item itself priced at the auction house, every
-- material the level 26-30 band can yield priced, and one enchanter.
local NOW = 100000
local function db(auctionUnit, enchanterSkill)
    return {
        version = 1,
        prices = {
            [2589] = { unit = auctionUnit, seen = NOW - 60, auctions = 3 },
            [11083] = { unit = 40, seen = NOW - 60, auctions = 2 },
            [11082] = { unit = 150, seen = NOW - 60, auctions = 1 },
            [10998] = { unit = 150, seen = NOW - 60, auctions = 1 },
            [11084] = { unit = 900, seen = NOW - 60, auctions = 1 },
        },
        enchanters = { ["guid-enchanter"] = enchanterSkill },
        settings = { vendor = true },
    }
end

local function chest(level)
    return { vendor = 50, quality = 2, itemLevel = level, equipLoc = "INVTYPE_CHEST" }
end

function tests.ConfirmedItemStillGetsDisenchantAdvice(ns, assert_eq)
    local lines = Tooltip.MarketLines(db(100, 225), 2589, chest(30), NOW,
        "guid-enchanter")
    local sawDisenchant = false
    for _, line in ipairs(lines) do
        if string.sub(line.text, 1, string.len("Disenchant: ~")) == "Disenchant: ~" then
            sawDisenchant = true
        end
    end
    assert_eq(sawDisenchant, true, "the disenchant value shows for level 30")
    assert_eq(lines[#lines].text, "Mehlo: disenchant it",
        "disenchanting beats the auction at this price")
end

-- A silent table must remove the disenchant line and the advice built
-- on it, without turning the remaining advice into a loss warning.
function tests.SilentItemGetsNoDisenchantValueAndNoAdviceForAnEnchanter(ns, assert_eq)
    local lines = Tooltip.MarketLines(db(200, 225), 2589, chest(25), NOW,
        "guid-enchanter")
    for _, line in ipairs(lines) do
        assert_eq(string.find(line.text, "Disenchant", 1, true), nil,
            "no disenchant value for a silent level")
        assert_eq(string.sub(line.text, 1, 6) ~= "Mehlo:", true,
            "no Mehlo advice for a silent level")
    end
    local sawVendor = false
    local sawBuyout = false
    for _, line in ipairs(lines) do
        if string.sub(line.text, 1, string.len("Vendor:")) == "Vendor:" then
            sawVendor = true
        end
        if string.sub(line.text, 1, string.len("Lowest buyout:")) == "Lowest buyout:" then
            sawBuyout = true
        end
    end
    assert_eq(sawVendor, true, "the vendor line stays")
    assert_eq(sawBuyout, true, "the buyout line stays")
end

function tests.SilentItemGetsNoAdviceWhenOnlyAnAltEnchants(ns, assert_eq)
    local lines = Tooltip.MarketLines(db(200, 225), 2589, chest(25), NOW,
        "guid-me")
    for _, line in ipairs(lines) do
        assert_eq(string.sub(line.text, 1, 6) ~= "Mehlo:", true,
            "no Mehlo advice when the alt is the enchanter")
        assert_eq(string.find(line.text, "Disenchant", 1, true), nil,
            "no disenchant value when the alt is the enchanter")
    end
end

function tests.SilentItemKeepsItsAdviceWhenNobodyEnchants(ns, assert_eq)
    local lines = Tooltip.MarketLines(db(200, 0), 2589, chest(25), NOW,
        "guid-enchanter")
    assert_eq(lines[#lines].text, "Mehlo: auction it",
        "ordinary advice stays when nobody can disenchant")
end

function tests.BlueItemGetsNoAdviceForAnEnchanter(ns, assert_eq)
    local lines = Tooltip.MarketLines(db(200, 225), 2589,
        { vendor = 50, quality = 3, itemLevel = 30, equipLoc = "INVTYPE_CHEST" },
        NOW, "guid-enchanter")
    for _, line in ipairs(lines) do
        assert_eq(string.find(line.text, "Disenchant", 1, true), nil,
            "no disenchant value for a blue item")
        assert_eq(string.sub(line.text, 1, 6) ~= "Mehlo:", true,
            "no Mehlo advice for a blue item")
    end
end

return tests
