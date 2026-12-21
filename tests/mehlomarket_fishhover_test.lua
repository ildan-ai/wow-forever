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
    "MehloMarket/Fish.lua",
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

local ABSENT = {}
local NOW = 1703203200 -- fixed clock for the tests

-- Longjaw Mud Snapper reagent row from Paths.lua: itemID 6289 cooks into recipe 4592.
local COOK_ROW = { prof = "Cooking", recipe = "Longjaw Mud Snapper", out = 4592, from = 50, to = 100, r = {{ id = 6289, n = 1 }} }
local LONGJAW_ID = 6289
local ROCKSCALE_ID = 6362
local OC_GUID = "guid-oc"

local function skillsDBFor(overrides)
    overrides = overrides or {}
    local charEntry = overrides.char or {
        name = "Mehl", surname = "Oc", lastSeen = NOW,
        professions = { Cooking = { skill = 53, max = 300, recipes = {
            { out = 6290, learned = true, name = "Other Recipe" },
        } } },
    }
    if overrides.noChar then
        return { version = 1, characters = {} }
    end
    return { version = 1, characters = { [OC_GUID] = charEntry } }
end

local function bagsDBFor(bagCount)
    return {
        characters = {
            [OC_GUID] = { bags = { [LONGJAW_ID] = bagCount } },
        },
    }
end

local function catchesFor(zoneMap)
    return function(_guid) return zoneMap end
end

local function emptyCatches() return {} end

local function erroringCatches()
    return function() error("boom") end
end

local function fishCtx(overrides)
    overrides = overrides or {}
    local function pick(key, default)
        if not overrides[key] then return default end
        if overrides[key] == ABSENT then return nil end
        return overrides[key]
    end
    return {
        now = NOW,
        playerGUID = OC_GUID,
        skillsDB = pick("skillsDB", skillsDBFor()),
        bagsDB = pick("bagsDB", bagsDBFor(21)),
        getCatches = pick("getCatches", emptyCatches),
    }
end

local function makePriceDB(now)
    return {
        version = 1,
        prices = { [LONGJAW_ID] = { unit = 10, seen = now - 86400, auctions = 1 } },
        settings = { vendor = true },
    }
end

local hoverGlobalNames = {
    "MehloSkillsDB", "MehloBagsDB", "MehloFishing_GetCatches",
    "UnitGUID", "time", "C_Item", "_tooltipCalls", "GameTooltip",
}

local function withHoverWorld(fn)
    local savedGlobals = {}
    for _, name in ipairs(hoverGlobalNames) do
        savedGlobals[name] = _G[name]
    end
    local ok, err = pcall(function()
        _G.time = function() return NOW end
        _G.UnitGUID = function() return OC_GUID end
        _G.C_Item = {
            GetItemInfo = function(id)
                if id == LONGJAW_ID then
                    return "Longjaw Mud Snapper", nil, 1, 1, nil, nil, nil, nil, "", nil, 0
                elseif id == ROCKSCALE_ID then
                    return "Rockscale Cod", nil, 1, 1, nil, nil, nil, nil, "", nil, 0
                end
                return nil
            end,
            GetItemInfoInstant = function(id) return id end,
        }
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
        fn()
    end)
    for _, name in ipairs(hoverGlobalNames) do
        _G[name] = savedGlobals[name]
    end
    if not ok then
        error(err, 0)
    end
end

local function hover(itemID)
    _G._tooltipCalls = {}
    Tooltip.OnItemTooltip(_G.GameTooltip, { id = itemID, lines = {} })
    local calls = _G._tooltipCalls or {}
    _G._tooltipCalls = nil
    return calls
end

-- The content text of every recorded tooltip call: args[1] when it is a
-- string, minus the single-space spacer AddLine(" ") the tooltip adds
-- before its own lines, which is not a content line.
local function shownTexts(calls)
    local texts = {}
    for _, call in ipairs(calls or {}) do
        local text = call.args and call.args[1]
        if type(text) == "string" and text ~= " " then
            texts[#texts + 1] = text
        end
    end
    return texts
end

return {
["tests.LongjawFullCase"] = function(ns, assert_eq)
    local Fish = marketNs.Fish
    assert(type(Fish) == "table", "Fish.lua did not define ns.Fish")

    local ctx = fishCtx()
    local lines = Fish.Lines(LONGJAW_ID, ctx)
    assert(type(lines) == "table", "Lines must return a table")
    assert(#lines >= 3, "expected at least 3 lines, got " .. #lines)

    assert_eq(lines[1].text, "Cooks into Longjaw Mud Snapper, Cooking 50 to 100")
    assert_eq(lines[2].text, "Mehl Oc: Cooking 53 (saved today), recipe not learned")
    assert_eq(lines[3].text, "In your bags: 21, about 19 Cooking points (estimate)")

    for i = 1, #lines do
        assert_eq(lines[i].wrap, true, "line " .. i .. " must have wrap=true")
        assert(lines[i].text:find("nil", 1, true) == nil, "line " .. i .. " contains 'nil'")
    end
end,

["tests.LongjawWithCatchLine"] = function(ns, assert_eq)
    local Fish = marketNs.Fish
    local catchZone = { ["Stranglethorn Vale"] = { [LONGJAW_ID] = { count = 3, first = NOW - 7200, last = NOW - 172800 } } }
    local ctx = fishCtx({ getCatches = catchesFor(catchZone) })
    local lines = Fish.Lines(LONGJAW_ID, ctx)
    assert(#lines >= 4, "expected at least 4 lines with catch, got " .. #lines)

    local foundCatch = false
    for _, line in ipairs(lines) do
        if line.text:find("Caught by you:", 1, true) then
            foundCatch = true
            assert_eq(line.text, "Caught by you: 3, Stranglethorn Vale, 2d ago")
        end
    end
    assert(foundCatch, "no catch line found")

    for i = 1, #lines do
        assert_eq(lines[i].wrap, true, "line " .. i .. " must have wrap=true")
        assert(lines[i].text:find("nil", 1, true) == nil, "line " .. i .. " contains 'nil'")
    end
end,

["tests.RecipeKnownVariant"] = function(ns, assert_eq)
    local Fish = marketNs.Fish
    local charEntry = {
        name = "Mehl", surname = "Oc", lastSeen = NOW,
        professions = { Cooking = { skill = 53, max = 300, recipes = {
            { out = 4592, learned = true, name = "Longjaw Mud Snapper" },
        } } },
    }
    local sdb = skillsDBFor({ char = charEntry })
    local ctx = fishCtx({ skillsDB = sdb })
    local lines = Fish.Lines(LONGJAW_ID, ctx)
    local foundSkillLine = false
    for _, line in ipairs(lines) do
        if line.text:find("recipe known", 1, true) then
            foundSkillLine = true
            assert_eq(line.text, "Mehl Oc: Cooking 53 (saved today), recipe known")
        end
    end
    assert(foundSkillLine, "no 'recipe known' line found")
end,

["tests.AgeOfThreeDays"] = function(ns, assert_eq)
    local Fish = marketNs.Fish
    local charEntry = {
        name = "Mehl", surname = "Oc", lastSeen = NOW - 3 * 86400,
        professions = { Cooking = { skill = 53, max = 300, recipes = {
            { out = 6290, learned = true, name = "Other Recipe" },
        } } },
    }
    local sdb = skillsDBFor({ char = charEntry })
    local ctx = fishCtx({ skillsDB = sdb })
    local lines = Fish.Lines(LONGJAW_ID, ctx)
    local foundAgeLine = false
    for _, line in ipairs(lines) do
        if line.text:find("3d ago", 1, true) then
            foundAgeLine = true
            assert_eq(line.text, "Mehl Oc: Cooking 53 (saved 3d ago), recipe not learned")
        end
    end
    assert(foundAgeLine, "no '3d ago' line found")
end,

["tests.MissingLastSeenOmitsAge"] = function(ns, assert_eq)
    local Fish = marketNs.Fish
    local charEntry = {
        name = "Mehl", surname = "Oc",
        professions = { Cooking = { skill = 53, max = 300, recipes = {
            { out = 6290, learned = true, name = "Other Recipe" },
        } } },
    }
    local sdb = skillsDBFor({ char = charEntry })
    local ctx = fishCtx({ skillsDB = sdb })
    local lines = Fish.Lines(LONGJAW_ID, ctx)
    local foundNoAgeLine = false
    for _, line in ipairs(lines) do
        if line.text:find("Mehl Oc: Cooking", 1, true) then
            foundNoAgeLine = true
            assert(line.text:find(" (saved", 1, true) == nil, "should not contain '(saved' when lastSeen missing: " .. line.text)
        end
    end
    assert(foundNoAgeLine, "no skill line found without saved age")
end,

["tests.PointsCappedByRankLow"] = function(ns, assert_eq)
    local Fish = marketNs.Fish
    local charEntry = {
        name = "Mehl", surname = "Oc", lastSeen = NOW,
        professions = { Cooking = { skill = 95, max = 300, recipes = {
            { out = 6290, learned = true, name = "Other Recipe" },
        } } },
    }
    local sdb = skillsDBFor({ char = charEntry })
    local ctx = fishCtx({ skillsDB = sdb })
    local lines = Fish.Lines(LONGJAW_ID, ctx)
    local foundPointsLine = false
    for _, line in ipairs(lines) do
        if line.text:find("In your bags:", 1, true) then
            foundPointsLine = true
            assert_eq(line.text, "In your bags: 21, about 5 Cooking points (estimate)")
        end
    end
    assert(foundPointsLine, "no points line found for rank 95")
end,

["tests.PointsCappedByRankMaxOrMore"] = function(ns, assert_eq)
    local Fish = marketNs.Fish
    local charEntry = {
        name = "Mehl", surname = "Oc", lastSeen = NOW,
        professions = { Cooking = { skill = 100, max = 300, recipes = {
            { out = 6290, learned = true, name = "Other Recipe" },
        } } },
    }
    local sdb = skillsDBFor({ char = charEntry })
    local ctx = fishCtx({ skillsDB = sdb })
    local lines = Fish.Lines(LONGJAW_ID, ctx)
    local foundBagLineOnly = false
    for _, line in ipairs(lines) do
        if line.text:find("In your bags:", 1, true) then
            foundBagLineOnly = true
            assert_eq(line.text, "In your bags: 21")
            assert(line.text:find("Cooking points", 1, true) == nil, "should omit estimate when p<=0: " .. line.text)
        end
    end
    assert(foundBagLineOnly, "no bags-only line found for rank 100")
end,

["tests.RockscalesOnlyCatchLine"] = function(ns, assert_eq)
    local Fish = marketNs.Fish
    local catchZone = { ["Stranglethorn Vale"] = { [ROCKSCALE_ID] = { count = 1, first = NOW, last = NOW } } }
    local ctx = fishCtx({ getCatches = catchesFor(catchZone) })
    local lines = Fish.Lines(ROCKSCALE_ID, ctx)
    assert(#lines == 1, "Rockscale should have exactly 1 line, got " .. #lines)
    assert_eq(lines[1].text, "Caught by you: 1, Stranglethorn Vale, today")
    for _, line in ipairs(lines) do
        assert_eq(line.wrap, true, "catch line must have wrap=true")
        assert(line.text:find("nil", 1, true) == nil, "catch line contains 'nil'")
        assert(line.text:find("Cooks into", 1, true) == nil, "must not have Cooks into line")
    end
end,

["tests.RockscalesNilGetCatchesReturnsEmpty"] = function(ns, assert_eq)
    local Fish = marketNs.Fish
    local ctx = fishCtx({ getCatches = ABSENT })
    local lines = Fish.Lines(ROCKSCALE_ID, ctx)
    assert_eq(#lines, 0, "nil getCatches should yield empty array")
end,

["tests.RockscalesEmptyGetCatchesReturnsEmpty"] = function(ns, assert_eq)
    local Fish = marketNs.Fish
    local ctx = fishCtx({ getCatches = function(_) return {} end })
    local lines = Fish.Lines(ROCKSCALE_ID, ctx)
    assert_eq(#lines, 0, "empty getCatches result should yield empty array")
end,

["tests.AbsentSkillsDBDropsOwnLines"] = function(ns, assert_eq)
    local Fish = marketNs.Fish
    local ctx = fishCtx({ skillsDB = ABSENT })
    local lines = Fish.Lines(LONGJAW_ID, ctx)
    assert_eq(#lines, 2, "with skillsDB ABSENT expected exactly 2 lines, got " .. #lines)
    assert_eq(lines[1].text, "Cooks into Longjaw Mud Snapper, Cooking 50 to 100")
    assert_eq(lines[2].text, "In your bags: 21")
end,

["tests.AbsentBagsDBDropsOwnLines"] = function(ns, assert_eq)
    local Fish = marketNs.Fish
    local ctx = fishCtx({ bagsDB = ABSENT })
    local lines = Fish.Lines(LONGJAW_ID, ctx)
    assert_eq(#lines, 2, "with bagsDB ABSENT expected exactly 2 lines, got " .. #lines)
    assert_eq(lines[1].text, "Cooks into Longjaw Mud Snapper, Cooking 50 to 100")
    assert_eq(lines[2].text, "Mehl Oc: Cooking 53 (saved today), recipe not learned")
end,

["tests.AbsentGetCatchesDropsOwnLines"] = function(ns, assert_eq)
    local Fish = marketNs.Fish
    local ctx = fishCtx({ getCatches = ABSENT })
    local lines = Fish.Lines(LONGJAW_ID, ctx)
    assert_eq(#lines, 3, "with getCatches ABSENT expected exactly 3 lines, got " .. #lines)
    assert_eq(lines[1].text, "Cooks into Longjaw Mud Snapper, Cooking 50 to 100")
    assert_eq(lines[2].text, "Mehl Oc: Cooking 53 (saved today), recipe not learned")
    assert_eq(lines[3].text, "In your bags: 21, about 19 Cooking points (estimate)")
end,

["tests.ErroringGetCatchesDropsOnlyCatchLine"] = function(ns, assert_eq)
    local Fish = marketNs.Fish
    local ctx = fishCtx({ getCatches = erroringCatches() })
    local lines = Fish.Lines(LONGJAW_ID, ctx)
    assert_eq(#lines, 3, "with erroring getCatches expected exactly 3 lines, got " .. #lines)
    assert_eq(lines[1].text, "Cooks into Longjaw Mud Snapper, Cooking 50 to 100")
    assert_eq(lines[2].text, "Mehl Oc: Cooking 53 (saved today), recipe not learned")
    assert_eq(lines[3].text, "In your bags: 21, about 19 Cooking points (estimate)")
end,

["tests.NonTableRecipesOmitsOnlyTheRecipeClause"] = function(ns, assert_eq)
    local Fish = marketNs.Fish
    local charEntry = {
        name = "Mehl", surname = "Oc", lastSeen = NOW,
        professions = { Cooking = { skill = 53, max = 300, recipes = "unavailable" } },
    }
    local sdb = skillsDBFor({ char = charEntry })
    local ctx = fishCtx({ skillsDB = sdb })
    local lines = Fish.Lines(LONGJAW_ID, ctx)
    assert_eq(#lines, 3, "expected exactly 3 lines, got " .. #lines)
    assert_eq(lines[1].text, "Cooks into Longjaw Mud Snapper, Cooking 50 to 100")
    assert_eq(lines[2].text, "Mehl Oc: Cooking 53 (saved today)")
    assert_eq(lines[3].text, "In your bags: 21, about 19 Cooking points (estimate)")
end,

["tests.IncompleteRecipeRowDoesNotHideCatchLine"] = function(ns, assert_eq)
    local Fish = marketNs.Fish
    local targetEntry = nil
    for _, e in ipairs(marketNs.Paths.entries) do
        if e.prof == "Cooking" and type(e.r) == "table" then
            for _, reagent in ipairs(e.r) do
                if type(reagent) == "table" and reagent.id == LONGJAW_ID then
                    targetEntry = e
                    break
                end
            end
        end
        if targetEntry then break end
    end
    assert(targetEntry, "could not find Longjaw cooking entry")
    local savedFrom = targetEntry.from
    targetEntry.from = nil
    local ok, err = pcall(function()
        local catchZone = { ["Stranglethorn Vale"] = { [LONGJAW_ID] = { count = 5, first = NOW, last = NOW } } }
        local ctx = fishCtx({ getCatches = catchesFor(catchZone) })
        local lines = Fish.Lines(LONGJAW_ID, ctx)
        assert_eq(#lines, 1, "expected exactly 1 line, got " .. #lines)
        assert_eq(lines[1].text, "Caught by you: 5, Stranglethorn Vale, today")
    end)
    targetEntry.from = savedFrom
    if not ok then error(err, 0) end
end,

["tests.WrongShapesReturnCookingLineOnly"] = function(ns, assert_eq)
    local Fish = marketNs.Fish
    local ctx = fishCtx({
        skillsDB = { version = 1, characters = { x = "junk" } },
        bagsDB = { characters = "junk" },
        getCatches = function() return "junk" end,
    })
    local ok, lines = pcall(Fish.Lines, LONGJAW_ID, ctx)
    assert(ok, "wrong shapes must not error")
    assert(type(lines) == "table", "Lines must return a table")
    assert_eq(#lines, 1, "expected exactly 1 line, got " .. #lines)
    assert_eq(lines[1].text, "Cooks into Longjaw Mud Snapper, Cooking 50 to 100")
end,

["tests.NilPathsReturnsNoError"] = function(ns, assert_eq)
    local Fish = marketNs.Fish
    local savedPaths = marketNs.Paths
    marketNs.Paths = nil
    local ctx = fishCtx()
    local ok, lines = pcall(function() return Fish.Lines(LONGJAW_ID, ctx) end)
    marketNs.Paths = savedPaths
    assert(ok, "ns.Paths=nil must not error: " .. tostring(lines))
    assert(type(lines) == "table", "Lines must return a table")
    assert_eq(#lines, 0, "empty getCatches with nil Paths should yield empty array, got " .. #lines)
end,

["tests.AllLinesHaveWrapAndNoNil"] = function(ns, assert_eq)
    local Fish = marketNs.Fish
    local cases = {
        { id = LONGJAW_ID, ctx = fishCtx() },
        { id = LONGJAW_ID, ctx = fishCtx({ getCatches = catchesFor({ ["STV"] = { [LONGJAW_ID] = { count = 5, first = NOW, last = NOW - 100 } } }) }) },
        { id = ROCKSCALE_ID, ctx = fishCtx({ getCatches = function(_) return { ["STV"] = { [ROCKSCALE_ID] = { count = 1, first = NOW, last = NOW } } } end }) },
    }
    for _, c in ipairs(cases) do
        local lines = Fish.Lines(c.id, c.ctx)
        for i = 1, #lines do
            assert_eq(lines[i].wrap, true, "item " .. c.id .. " line " .. i .. " must have wrap=true")
            assert(lines[i].text:find("nil", 1, true) == nil, "item " .. c.id .. " line " .. i .. " contains 'nil': " .. lines[i].text)
        end
    end
end,

["tests.MultiZoneCatchAggregatesTotal"] = function(ns, assert_eq)
    local Fish = marketNs.Fish
    local catchZone = {
        ["Barrens"] = { [LONGJAW_ID] = { count = 2, first = NOW - 86400, last = NOW } },
        ["Stranglethorn Vale"] = { [LONGJAW_ID] = { count = 5, first = NOW - 172800, last = NOW - 86400 } },
    }
    local ctx = fishCtx({ getCatches = catchesFor(catchZone) })
    local lines = Fish.Lines(LONGJAW_ID, ctx)
    local foundCatch = false
    for _, line in ipairs(lines) do
        if line.text:find("Caught by you:", 1, true) then
            foundCatch = true
            assert_eq(line.text, "Caught by you: 7, Stranglethorn Vale, 1d ago")
        end
    end
    assert(foundCatch, "no aggregated catch line found")
end,

["tests.ZeroCountOmitsCatchLine"] = function(ns, assert_eq)
    local Fish = marketNs.Fish
    local catchZone = { ["Stranglethorn Vale"] = { [LONGJAW_ID] = { count = 0, first = NOW, last = NOW } } }
    local ctx = fishCtx({ getCatches = catchesFor(catchZone) })
    local lines = Fish.Lines(LONGJAW_ID, ctx)
    for _, line in ipairs(lines) do
        assert(line.text:find("Caught by you:", 1, true) == nil, "zero count must omit catch line: " .. line.text)
    end
end,

["tests.BankHeldItemsNotCountedInBags"] = function(ns, assert_eq)
    local Fish = marketNs.Fish
    local bdb = bagsDBFor(21)
    bdb.characters[OC_GUID].bank = { [LONGJAW_ID] = 40 }
    local ctx = fishCtx({ bagsDB = bdb })
    local lines = Fish.Lines(LONGJAW_ID, ctx)
    local foundBagLine = false
    for _, line in ipairs(lines) do
        if line.text:find("In your bags:", 1, true) then
            foundBagLine = true
            assert_eq(line.text, "In your bags: 21, about 19 Cooking points (estimate)")
        end
    end
    assert(foundBagLine, "bag line must still show when bank has extra items")
end,

["tests.TooltipGlueWithAllFishSources"] = function(ns, assert_eq)
    withHoverWorld(function()
        _G.MehloSkillsDB = skillsDBFor()
        _G.MehloBagsDB = bagsDBFor(21)
        local catchZone = { ["Stranglethorn Vale"] = { [LONGJAW_ID] = { count = 3, first = NOW - 7200, last = NOW - 172800 } } }
        _G.MehloFishing_GetCatches = function(_) return catchZone end

        marketNs.db = makePriceDB(NOW)

        local calls = hover(LONGJAW_ID)
        local texts = shownTexts(calls)

        assert_eq(#texts, 5, "expected exactly 5 text lines, got " .. #texts)
        assert(texts[1]:find("Lowest buyout", 1, true), "first line must contain Lowest buyout")
        assert_eq(texts[2], "Cooks into Longjaw Mud Snapper, Cooking 50 to 100")
        assert_eq(texts[3], "Mehl Oc: Cooking 53 (saved today), recipe not learned")
        assert_eq(texts[4], "In your bags: 21, about 19 Cooking points (estimate)")
        assert_eq(texts[5], "Caught by you: 3, Stranglethorn Vale, 2d ago")

        -- Fish calls (not price) must carry args[5] == true.
        local fishCount = 0
        for idx, call in ipairs(calls) do
            local firstArg = call.args[1]
            if type(firstArg) == "string" and (
                firstArg:find("Cooks into", 1, true) or
                firstArg:find("Mehl Oc:", 1, true) or
                firstArg:find("In your bags:", 1, true) or
                firstArg:find("Caught by you:", 1, true)
            ) then
                fishCount = fishCount + 1
                assert_eq(call.args[5], true, "fish line call " .. idx .. " must pass true as 5th arg")
            end
        end

        assert_eq(fishCount, 4, "expected exactly 4 fish calls, got " .. fishCount)
    end)
end,

["tests.TooltipGlueRockscaleWithPriceAndCatch"] = function(ns, assert_eq)
    withHoverWorld(function()
        _G.MehloSkillsDB = nil
        _G.MehloBagsDB = nil
        local catchZone = { ["Stranglethorn Vale"] = { [ROCKSCALE_ID] = { count = 1, first = NOW, last = NOW } } }
        _G.MehloFishing_GetCatches = function(_) return catchZone end

        marketNs.db = {
            version = 1,
            prices = { [ROCKSCALE_ID] = { unit = 5, seen = NOW - 3600, auctions = 2 } },
            settings = { vendor = true },
        }

        local calls = hover(ROCKSCALE_ID)
        local texts = shownTexts(calls)

        assert_eq(#texts, 2, "expected exactly 2 text lines, got " .. #texts)
        assert(texts[1]:find("Lowest buyout", 1, true), "first line must contain Lowest buyout")
        assert_eq(texts[2], "Caught by you: 1, Stranglethorn Vale, today")
    end)
end,

["tests.TooltipGlueRockscaleNoPriceOnlyCatch"] = function(ns, assert_eq)
    withHoverWorld(function()
        _G.MehloSkillsDB = nil
        _G.MehloBagsDB = nil
        local catchZone = { ["Stranglethorn Vale"] = { [ROCKSCALE_ID] = { count = 1, first = NOW, last = NOW } } }
        _G.MehloFishing_GetCatches = function(_) return catchZone end

        marketNs.db = {
            version = 1,
            prices = {},
            settings = { vendor = true },
        }

        local calls = hover(ROCKSCALE_ID)
        local texts = shownTexts(calls)

        assert_eq(#texts, 1, "expected exactly 1 text line, got " .. #texts)
        assert_eq(texts[1], "Caught by you: 1, Stranglethorn Vale, today")
    end)
end,

-- Tooltip.OnItemTooltip reaches KeepVerdict through the module table,
-- so the stub below swaps it there and puts it back afterwards even
-- when an assertion fails (pcall, restore, re-raise). Each verdict
-- renders as one AddLine call; every content AddLine of each hover must
-- carry args[5] == true. AddDoubleLine calls are left out on purpose.
["tests.TooltipTextLinesWrapIncludingVerdicts"] = function(ns, assert_eq)
    local savedKeepVerdict = Tooltip.KeepVerdict
    local ok, err = pcall(function()
        withHoverWorld(function()
            _G.MehloSkillsDB = nil
            _G.MehloBagsDB = nil
            _G.MehloFishing_GetCatches = nil
            marketNs.db = makePriceDB(NOW)

            local cases = {
                { kind = "keep",
                  verdict = { kind = "keep", make = "Elixir" },
                  expect = "Mehlo: use it to make Elixir" },
                { kind = "send",
                  verdict = { kind = "send", to = "Alt", make = "Elixir" },
                  expect = "Mehlo: send it to Alt to make Elixir" },
                { kind = "maybe",
                  verdict = { kind = "maybe", name = "Alt", prof = "Alchemy" },
                  expect = "Mehlo: Alt may need this for Alchemy. Open their profession window to check." },
            }
            for _, case in ipairs(cases) do
                -- One stub per verdict, returned right before its hover.
                Tooltip.KeepVerdict = function() return case.verdict end
                local calls = hover(LONGJAW_ID)
                Tooltip.KeepVerdict = savedKeepVerdict

                local found = false
                for _, call in ipairs(calls) do
                    if call.kind == "AddLine" then
                        local firstArg = call.args[1]
                        if type(firstArg) == "string" and firstArg ~= " " then
                            -- The wrap flag on every content line, the verdict included.
                            assert_eq(call.args[5], true,
                                case.kind .. " verdict tooltip: content AddLine must pass true as 5th arg")
                            if firstArg == case.expect then
                                found = true
                            end
                        end
                    end
                end
                assert(found, "no recorded call whose first argument is: " .. case.expect)
            end
        end)
    end)
    Tooltip.KeepVerdict = savedKeepVerdict
    if not ok then error(err, 0) end
end,

["tests.TooltipGlueAbsentFishGlobalsKeepsPriceAndCookLine"] = function(ns, assert_eq)
    withHoverWorld(function()
        _G.MehloSkillsDB = nil
        _G.MehloBagsDB = nil
        _G.MehloFishing_GetCatches = nil

        marketNs.db = makePriceDB(NOW)

        local ok, calls = pcall(hover, LONGJAW_ID)
        assert(ok, "hover must not raise: " .. tostring(calls))

        local texts = shownTexts(calls)

        assert_eq(#texts, 2, "expected exactly 2 text lines, got " .. #texts)
        assert(texts[1]:find("Lowest buyout", 1, true), "first line must contain Lowest buyout")
        assert_eq(texts[2], "Cooks into Longjaw Mud Snapper, Cooking 50 to 100")
    end)
end,

["tests.OnlyCurrentCharacterLine"] = function(ns, assert_eq)
    local Fish = marketNs.Fish
    
    local sdb = {
        version = 1,
        characters = {
            [OC_GUID] = {
                name = "Mehl", surname = "Oc", lastSeen = NOW,
                professions = { Cooking = { skill = 53, max = 300, recipes = {
                    { out = 6290, learned = true, name = "Other Recipe" },
                } } },
            },
            ["guid-other"] = {
                name = "Other", surname = "Om", lastSeen = NOW,
                professions = { Cooking = { skill = 80, max = 300, recipes = {} } },
            },
        },
    }
    
    local ctx = fishCtx({ skillsDB = sdb })
    local lines = Fish.Lines(LONGJAW_ID, ctx)
    
    assert(#lines == 3, "expected exactly 3 lines, got " .. #lines)
    assert_eq(lines[1].text, "Cooks into Longjaw Mud Snapper, Cooking 50 to 100")
    assert_eq(lines[2].text, "Mehl Oc: Cooking 53 (saved today), recipe not learned")
    assert_eq(lines[3].text, "In your bags: 21, about 19 Cooking points (estimate)")
    
    for i = 1, #lines do
        assert(lines[i].text:find("Om", 1, true) == nil, "line " .. i .. " must not mention Om")
    end
end,

["tests.CurrentCharacterWithoutCookingGetsNoCharacterLine"] = function(ns, assert_eq)
    local Fish = marketNs.Fish
    
    local sdb = {
        version = 1,
        characters = {
            ["guid-other"] = {
                name = "Other", surname = "Om", lastSeen = NOW,
                professions = {},
            },
        },
    }
    
    local ctx = fishCtx({ skillsDB = sdb })
    local lines = Fish.Lines(LONGJAW_ID, ctx)
    
    assert(#lines == 2, "expected exactly 2 lines, got " .. #lines)
    assert_eq(lines[1].text, "Cooks into Longjaw Mud Snapper, Cooking 50 to 100")
    assert_eq(lines[2].text, "In your bags: 21")
end,

["tests.CatfishBelowRangeShowsBagsCountOnly"] = function(ns, assert_eq)
    local Fish = marketNs.Fish
    
    local CATFISH_ID = 6308
    local bdb = {
        characters = {
            [OC_GUID] = { bags = { [CATFISH_ID] = 16 } },
        },
    }
    
    local ctx = fishCtx({ bagsDB = bdb })
    local lines = Fish.Lines(CATFISH_ID, ctx)
    
    local foundBagLine = false
    for _, line in ipairs(lines) do
        if line.text:find("In your bags:", 1, true) then
            foundBagLine = true
            assert_eq(line.text, "In your bags: 16")
        end
    end
    assert(foundBagLine, "no bags line found for Catfish")
end,

["tests.CatfishInRangeShowsPoints"] = function(ns, assert_eq)
    local Fish = marketNs.Fish
    
    local CATFISH_ID = 6308
    local bdb = {
        characters = {
            [OC_GUID] = { bags = { [CATFISH_ID] = 16 } },
        },
    }
    
    local charEntry = {
        name = "Mehl", surname = "Oc", lastSeen = NOW,
        professions = { Cooking = { skill = 120, max = 300, recipes = {
            { out = 6290, learned = true, name = "Other Recipe" },
        } } },
    }
    local sdb = skillsDBFor({ char = charEntry })
    
    local ctx = fishCtx({ bagsDB = bdb, skillsDB = sdb })
    local lines = Fish.Lines(CATFISH_ID, ctx)
    
    local foundBagLine = false
    for _, line in ipairs(lines) do
        if line.text:find("In your bags:", 1, true) then
            foundBagLine = true
            assert_eq(line.text, "In your bags: 16, about 14 Cooking points (estimate)")
        end
    end
    assert(foundBagLine, "no bags line with points found for Catfish in range")
end,

["tests.PointsNotShownAtOrAboveRangeEnd"] = function(ns, assert_eq)
    local Fish = marketNs.Fish
    
    local CATFISH_ID = 6308
    local bdb = {
        characters = {
            [OC_GUID] = { bags = { [CATFISH_ID] = 16 } },
        },
    }
    
    local charEntry = {
        name = "Mehl", surname = "Oc", lastSeen = NOW,
        professions = { Cooking = { skill = 150, max = 300, recipes = {
            { out = 6290, learned = true, name = "Other Recipe" },
        } } },
    }
    local sdb = skillsDBFor({ char = charEntry })
    
    local ctx = fishCtx({ bagsDB = bdb, skillsDB = sdb })
    local lines = Fish.Lines(CATFISH_ID, ctx)
    
    local foundBagLine = false
    for _, line in ipairs(lines) do
        if line.text:find("In your bags:", 1, true) then
            foundBagLine = true
            assert_eq(line.text, "In your bags: 16")
            assert(line.text:find("Cooking points", 1, true) == nil, "should omit estimate when rank >= range.to: " .. line.text)
        end
    end
    assert(foundBagLine, "no bags-only line found for Catfish at rank 150")
end,
}