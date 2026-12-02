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

local Tooltip = marketNs.Tooltip
assert(type(Tooltip) == "table", "Data.lua did not define ns.Tooltip")

-- A chest with a vendor price, a fresh listing and every disenchant
-- material priced: the full block, auction the best advice.
local function pricedDB(now)
    return {
        version = 1,
        prices = {
            [2589] = { unit = 200, seen = now - 7200, auctions = 3 },
            [11083] = { unit = 40, seen = now - 60, auctions = 2 },
            [10998] = { unit = 150, seen = now - 60, auctions = 1 },
            [11084] = { unit = 900, seen = now - 60, auctions = 1 },
        },
        enchanters = { ["guid-enchanter"] = 225 },
        settings = { vendor = true },
    }
end

local NOW = 100000
local CHEST = { quality = 2, itemLevel = 25, equipLoc = "INVTYPE_CHEST", vendor = 50 }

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

-- The baseline block the owner rule stands on.
local function baselineLines()
    return Tooltip.MarketLines(pricedDB(NOW), 2589, CHEST, NOW, "guid-enchanter",
        nil, nil, { bind = "unbound" })
end

local tests = {}

function tests.MarketLinesWithoutGearUpgradeKeepAdvice(ns, assert_eq)
    local lines = baselineLines()
    assert_eq(#lines, 4, "vendor, buyout, disenchant and advice")
    assert_eq(hasAdvice(lines, "auction it"), true,
        "the auction advice shows for an unbound chest")
end

function tests.MarketLinesGearUpgradeDropsOnlyAdvice(ns, assert_eq)
    local baseline = baselineLines()
    local expected = {}
    local removed = false
    for _, line in ipairs(baseline) do
        if not removed and startsMehlo(line) then
            removed = true
        else
            expected[#expected + 1] = line
        end
    end
    assert_eq(removed, true, "the baseline carries an advice line to drop")

    local lines = Tooltip.MarketLines(pricedDB(NOW), 2589, CHEST, NOW,
        "guid-enchanter", nil, nil, { bind = "unbound", gearUpgrade = true })
    assert_eq(#lines, #baseline - 1, "exactly one line went")
    assert_eq(sameLines(lines, expected), true,
        "every remaining line is the baseline line it replaced")
    for _, line in ipairs(lines) do
        assert_eq(startsMehlo(line), false, "no Mehlo advice remains")
    end
end

function tests.MarketLinesGearUpgradeFalseOrOtherValuesChangeNothing(ns, assert_eq)
    local baseline = baselineLines()
    for _, value in ipairs({ false, "upgrade", 1 }) do
        local lines = Tooltip.MarketLines(pricedDB(NOW), 2589, CHEST, NOW,
            "guid-enchanter", nil, nil, { bind = "unbound", gearUpgrade = value })
        assert_eq(sameLines(lines, baseline), true,
            "gearUpgrade " .. tostring(value) .. " changes nothing")
    end
end

function tests.MarketLinesGearUpgradeKeepsKeepVerdict(ns, assert_eq)
    local cases = {
        { kind = "keep", make = "Elixir", text = "Mehlo: keep it to make Elixir" },
        { kind = "send", to = "Alt", make = "Elixir",
            text = "Mehlo: send it to Alt to make Elixir" },
        { kind = "maybe", name = "Alt", prof = "Alchemy",
            text = "Mehlo: Alt may need this for Alchemy. Open their profession window to check." },
    }
    for index, verdict in ipairs(cases) do
        local without = Tooltip.MarketLines(pricedDB(NOW), 2589, CHEST, NOW,
            "guid-enchanter", nil, nil, { bind = "unbound", keep = verdict })
        local with = Tooltip.MarketLines(pricedDB(NOW), 2589, CHEST, NOW,
            "guid-enchanter", nil, nil,
            { bind = "unbound", keep = verdict, gearUpgrade = true })
        assert_eq(sameLines(with, without), true,
            "case " .. index .. ": gearUpgrade leaves the verdict lines alone")
        assert_eq(hasAdvice(with, cases[index].text), true,
            "case " .. index .. ": the verdict line still shows")
    end
end

-- The handler reads client globals directly: save them, stub them for
-- one tooltip build, and put everything back so the other tests see a
-- clean world. run() resets the recorded calls and builds one tooltip;
-- state carries the answers the stubs give so a test can flip them.
local function withHandlerWorld(fn)
    local names = { "GameTooltip", "C_Item", "time", "UnitGUID",
        "ITEM_SOULBOUND", "ITEM_BIND_ON_EQUIP", "BreakUpLargeNumbers",
        "MehloGear_UpgradeVerdict" }
    local saved = {}
    for _, name in ipairs(names) do
        saved[name] = _G[name]
    end

    local ok, err = pcall(function()
        local state = { equipLoc = "INVTYPE_CHEST", linkByGUID = nil }
        local calls = {}

        local function note(kind, ...)
            calls[#calls + 1] = { kind = kind, args = { ... } }
        end
        _G.GameTooltip = {
            AddLine = function(_, ...) note("AddLine", ...) end,
            AddDoubleLine = function(_, ...) note("AddDoubleLine", ...) end,
            GetOwner = function() return nil end,
        }
        _G.C_Item = {
            GetItemInfo = function()
                return nil, nil, 2, 25, nil, nil, nil, nil,
                    state.equipLoc, nil, 50
            end,
            GetItemLinkByGUID = function()
                return state.linkByGUID
            end,
        }
        _G.time = function() return 100000 end
        _G.UnitGUID = function() return "guid-me" end
        _G.ITEM_SOULBOUND = "Soulbound"
        _G.ITEM_BIND_ON_EQUIP = "Binds when equipped"
        _G.BreakUpLargeNumbers = function(n) return "N" .. n end

        local function run(data)
            calls = {}
            Tooltip.OnItemTooltip(_G.GameTooltip, data)
            return calls
        end

        marketNs.db = pricedDB(100000)
        fn(run, state)
    end)

    for _, name in ipairs(names) do
        _G[name] = saved[name]
    end
    marketNs.db = nil
    assert(ok, err)
end

local HYPERLINK = "|Hitem:2589::::::::|h[Chest]|h"
local RESOLVED = "|Hitem:2589::::::::|h[Resolved]|h"

local function itemData()
    return { id = 2589, hyperlink = HYPERLINK,
        lines = { { leftText = "Binds when equipped" } } }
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

local function carries(call, needle)
    for _, arg in ipairs(call.args) do
        if type(arg) == "string" and string.find(arg, needle, 1, true) then
            return true
        end
    end
    return false
end

local function texts(calls)
    local found = {}
    for _, call in ipairs(calls) do
        for _, arg in ipairs(call.args) do
            if type(arg) == "string" then
                found[#found + 1] = arg
            end
        end
    end
    return found
end

local function has(list, needle)
    for _, text in ipairs(list) do
        if string.find(text, needle, 1, true) then return true end
    end
    return false
end

function tests.HandlerAbsentGearKeepsToday(ns, assert_eq)
    withHandlerWorld(function(run)
        _G.MehloGear_UpgradeVerdict = nil
        local golden = run(itemData())
        local list = texts(golden)
        assert_eq(has(list, "Mehlo: auction it"), true,
            "without Gear the auction advice stays")
        assert_eq(has(list, "Lowest buyout"), true,
            "without Gear the buyout line stays")
    end)
end

function tests.HandlerUpgradeDropsOnlyTheAdviceLine(ns, assert_eq)
    withHandlerWorld(function(run)
        local golden = run(itemData())
        local seen = {}
        _G.MehloGear_UpgradeVerdict = function(link, lines)
            seen[#seen + 1] = { link = link, lines = lines }
            return "upgrade"
        end
        local calls = run(itemData())

        local expected = {}
        local removed = false
        for _, call in ipairs(golden) do
            if not removed and carries(call, "Mehlo: auction it") then
                removed = true
            else
                expected[#expected + 1] = call
            end
        end
        assert_eq(removed, true, "the golden carries the advice call")
        assert_eq(sameCalls(calls, expected), true,
            "exactly the advice call went, everything else in order")
        for _, text in ipairs(texts(calls)) do
            assert_eq(string.sub(text, 1, 7) == "Mehlo: ", false,
                "no Mehlo advice line remains")
        end
        assert_eq(#seen, 1, "the verdict was asked exactly once")
        assert_eq(seen[1].link, HYPERLINK, "the verdict got the hyperlink")
    end)
end

function tests.HandlerOtherAnswersKeepTodaysLines(ns, assert_eq)
    withHandlerWorld(function(run)
        _G.MehloGear_UpgradeVerdict = nil
        local golden = run(itemData())

        local cases = {
            function() return "not" end,
            function() return nil end,
            function() return "unknown" end,
            function() return true end,
            function() return "UPGRADE" end,
            function() error("boom") end,
        }
        for index, verdict in ipairs(cases) do
            _G.MehloGear_UpgradeVerdict = verdict
            local calls = run(itemData())
            assert_eq(sameCalls(calls, golden), true,
                "answer " .. index .. " keeps today's lines")
        end
    end)
end

function tests.HandlerUsesGuidResolvedLink(ns, assert_eq)
    withHandlerWorld(function(run, state)
        state.linkByGUID = RESOLVED
        local seen = {}
        _G.MehloGear_UpgradeVerdict = function(link)
            seen[#seen + 1] = link
            return "upgrade"
        end
        local data = itemData()
        data.guid = "Item-guid"
        run(data)
        assert_eq(#seen, 1, "the verdict was asked once")
        assert_eq(seen[1], RESOLVED, "the guid-resolved link, not the hyperlink")
    end)
end

function tests.HandlerSkipsNonGear(ns, assert_eq)
    withHandlerWorld(function(run, state)
        local seen = {}
        _G.MehloGear_UpgradeVerdict = function()
            seen[#seen + 1] = true
            return "upgrade"
        end
        -- An empty equipLoc is not a slot an upgrade can fill.
        state.equipLoc = ""
        local calls = run(itemData())
        assert_eq(#seen, 0, "an empty equipLoc asks nothing")
        assert_eq(has(texts(calls), "Mehlo: auction it"), true,
            "the advice stays for an empty equipLoc")

        state.equipLoc = nil
        calls = run(itemData())
        assert_eq(#seen, 0, "a missing equipLoc asks nothing")
        assert_eq(has(texts(calls), "Mehlo: auction it"), true,
            "the advice stays for a missing equipLoc")
    end)
end

function tests.HandlerKeepsAdviceWhenGearSaysNotOrNilForUnusable(ns, assert_eq)
    withHandlerWorld(function(run)
        -- A "not" from Gear leaves the market advice standing, and so
        -- does a nil answer.
        local cases = {
            function() return "not" end,
            function() return nil end,
        }
        for index, verdict in ipairs(cases) do
            _G.MehloGear_UpgradeVerdict = verdict
            local calls = run(itemData())
            assert_eq(has(texts(calls), "Mehlo: auction it"), true,
                "answer " .. index .. " keeps the advice")
        end
    end)
    withHandlerWorld(function(run, state)
        -- A non-equippable item is never gear's to win, even if the
        -- verdict function would have said upgrade.
        local seen = {}
        _G.MehloGear_UpgradeVerdict = function()
            seen[#seen + 1] = true
            return "upgrade"
        end
        state.equipLoc = nil
        local calls = run(itemData())
        assert_eq(#seen, 0, "a non-equippable item asks nothing")
        assert_eq(has(texts(calls), "Mehlo: auction it"), true,
            "the advice stays for a non-equippable item")
    end)
end

function tests.HandlerPassesTooltipLinesAsSecondArgument(ns, assert_eq)
    withHandlerWorld(function(run)
        local seen = {}
        _G.MehloGear_UpgradeVerdict = function(link, lines)
            seen[#seen + 1] = { link = link, lines = lines }
            return "upgrade"
        end
        local data = itemData()
        run(data)
        assert_eq(#seen, 1, "the verdict was asked once")
        assert_eq(seen[1].lines, data.lines,
            "the hovered tooltip's own lines went as the second argument")
        assert_eq(seen[1].link, HYPERLINK, "and the link as the first")
    end)
end

return tests
