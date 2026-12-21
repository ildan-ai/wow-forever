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

local NOW = 1703203200 -- Fri Dec 22 2023 00:00:00 UTC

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
    return {
        now = NOW,
        playerGUID = OC_GUID,
        skillsDB = (overrides.skillsDB ~= nil) and overrides.skillsDB or skillsDBFor(),
        bagsDB = (overrides.bagsDB ~= nil) and overrides.bagsDB or bagsDBFor(21),
        getCatches = (overrides.getCatches ~= nil) and overrides.getCatches or emptyCatches,
    }
end

local function makePriceDB(now)
    return {
        version = 1,
        prices = { [LONGJAW_ID] = { unit = 10, seen = now - 86400, auctions = 1 } },
        settings = { vendor = true },
    }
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
    local ctx = fishCtx({ getCatches = nil })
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
    local ctx = fishCtx({ skillsDB = nil })
    local lines = Fish.Lines(LONGJAW_ID, ctx)
    for _, line in ipairs(lines) do
        assert(line.text:find("Cooking", 1, true) == nil, "no cooking line when skillsDB nil: " .. line.text)
    end
end,

["tests.AbsentBagsDBDropsOwnLines"] = function(ns, assert_eq)
    local Fish = marketNs.Fish
    local ctx = fishCtx({ bagsDB = nil })
    local lines = Fish.Lines(LONGJAW_ID, ctx)
    for _, line in ipairs(lines) do
        assert(line.text:find("In your bags:", 1, true) == nil, "no bags line when bagsDB nil: " .. line.text)
    end
end,

["tests.AbsentGetCatchesDropsOwnLines"] = function(ns, assert_eq)
    local Fish = marketNs.Fish
    local ctx = fishCtx({ getCatches = nil })
    local lines = Fish.Lines(LONGJAW_ID, ctx)
    for _, line in ipairs(lines) do
        assert(line.text:find("Caught by you:", 1, true) == nil, "no catch line when getCatches nil: " .. line.text)
    end
end,

["tests.ErroringGetCatchesDropsOnlyCatchLine"] = function(ns, assert_eq)
    local Fish = marketNs.Fish
    local ctx = fishCtx({ getCatches = erroringCatches() })
    local lines = Fish.Lines(LONGJAW_ID, ctx)
    for _, line in ipairs(lines) do
        assert(line.text:find("Caught by you:", 1, true) == nil, "no catch line on getCatches error: " .. line.text)
    end
    assert(#lines >= 2, "other lines should still be present")
end,

["tests.NilPathsReturnsNoError"] = function(ns, assert_eq)
    local Fish = marketNs.Fish
    local savedPaths = marketNs.Paths
    marketNs.Paths = nil
    local ctx = fishCtx()
    local ok, err = pcall(function() Fish.Lines(LONGJAW_ID, ctx) end)
    marketNs.Paths = savedPaths
    assert(ok, "ns.Paths=nil must not error: " .. tostring(err))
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

["tests.TooltipGlueWithAllFishSources"] = function(ns, assert_eq)
    local savedGlobals = {}
    local globalNames = {
        "MehloSkillsDB", "MehloBagsDB", "MehloFishing_GetCatches",
        "UnitGUID", "time", "C_Item", "_tooltipCalls", "GameTooltip",
    }
    for _, name in ipairs(globalNames) do
        savedGlobals[name] = _G[name]
    end

    local restore = function()
        for _, name in ipairs(globalNames) do
            _G[name] = savedGlobals[name]
        end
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

        _G.MehloSkillsDB = skillsDBFor()
        _G.MehloBagsDB = bagsDBFor(21)
        local catchZone = { ["Stranglethorn Vale"] = { [LONGJAW_ID] = { count = 3, first = NOW - 7200, last = NOW - 172800 } } }
        _G.MehloFishing_GetCatches = function(_) return catchZone end

        marketNs.db = makePriceDB(NOW)

        _G._tooltipCalls = {}
        Tooltip.OnItemTooltip(_G.GameTooltip, { id = LONGJAW_ID, lines = {} })
        local calls = _G._tooltipCalls or {}
        _G._tooltipCalls = nil

        local texts = {}
        local fishCallIndices = {}
        for idx, call in ipairs(calls) do
            for _, arg in ipairs(call.args) do
                if type(arg) == "string" then
                    texts[#texts + 1] = arg
                    break
                end
            end
        end

        assert(#texts >= 4, "expected at least 4 text lines (price + 3 longjaw), got " .. #texts)
        assert(texts[1]:find("Lowest buyout", 1, true), "first line must be Lowest buyout")

        assert(texts[2]:find("Cooks into Longjaw Mud Snapper", 1, true), "second line should be Cooks into")
        assert(texts[3]:find("Mehl Oc: Cooking 53", 1, true), "third line should be skill line")
        assert(texts[4]:find("In your bags: 21", 1, true), "fourth line should be bags line")

        for idx, call in ipairs(calls) do
            local firstArg = call.args[1]
            if type(firstArg) == "string" and (
                firstArg:find("Cooks into", 1, true) or
                firstArg:find("Mehl Oc:", 1, true) or
                firstArg:find("In your bags:", 1, true) or
                firstArg:find("Caught by you:", 1, true)
            ) then
                fishCallIndices[#fishCallIndices + 1] = idx
                assert_eq(call.args[5], true, "fish line call " .. idx .. " must pass true as 5th arg")
            end
        end

        assert(#fishCallIndices >= 3, "expected at least 3 fish lines, got " .. #fishCallIndices)

        restore()
    end)

    restore()
    if not ok then
        error(err, 0)
    end
end,

["tests.TooltipGlueRockscaleWithPriceAndCatch"] = function(ns, assert_eq)
    local savedGlobals = {}
    local globalNames = {
        "MehloSkillsDB", "MehloBagsDB", "MehloFishing_GetCatches",
        "UnitGUID", "time", "C_Item", "_tooltipCalls", "GameTooltip",
    }
    for _, name in ipairs(globalNames) do
        savedGlobals[name] = _G[name]
    end

    local restore = function()
        for _, name in ipairs(globalNames) do
            _G[name] = savedGlobals[name]
        end
    end

    local ok, err = pcall(function()
        _G.time = function() return NOW end
        _G.UnitGUID = function() return OC_GUID end
        _G.C_Item = {
            GetItemInfo = function(id)
                if id == ROCKSCALE_ID then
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

        _G.MehloSkillsDB = nil
        _G.MehloBagsDB = nil
        local catchZone = { ["Stranglethorn Vale"] = { [ROCKSCALE_ID] = { count = 1, first = NOW, last = NOW } } }
        _G.MehloFishing_GetCatches = function(_) return catchZone end

        marketNs.db = {
            version = 1,
            prices = { [ROCKSCALE_ID] = { unit = 5, seen = NOW - 3600, auctions = 2 } },
            settings = { vendor = true },
        }

        _G._tooltipCalls = {}
        Tooltip.OnItemTooltip(_G.GameTooltip, { id = ROCKSCALE_ID, lines = {} })
        local calls = _G._tooltipCalls or {}
        _G._tooltipCalls = nil

        local texts = {}
        for _, call in ipairs(calls) do
            for _, arg in ipairs(call.args) do
                if type(arg) == "string" then
                    texts[#texts + 1] = arg
                    break
                end
            end
        end

        assert(#texts >= 2, "expected price + catch lines, got " .. #texts)
        assert(texts[1]:find("Lowest buyout", 1, true), "first line must be Lowest buyout")
        assert(texts[2]:find("Caught by you:", 1, true), "second line must be catch line")

        restore()
    end)

    restore()
    if not ok then
        error(err, 0)
    end
end,

["tests.TooltipGlueRockscaleNoPriceOnlyCatch"] = function(ns, assert_eq)
    local savedGlobals = {}
    local globalNames = {
        "MehloSkillsDB", "MehloBagsDB", "MehloFishing_GetCatches",
        "UnitGUID", "time", "C_Item", "_tooltipCalls", "GameTooltip",
    }
    for _, name in ipairs(globalNames) do
        savedGlobals[name] = _G[name]
    end

    local restore = function()
        for _, name in ipairs(globalNames) do
            _G[name] = savedGlobals[name]
        end
    end

    local ok, err = pcall(function()
        _G.time = function() return NOW end
        _G.UnitGUID = function() return OC_GUID end
        _G.C_Item = {
            GetItemInfo = function(id)
                if id == ROCKSCALE_ID then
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

        _G.MehloSkillsDB = nil
        _G.MehloBagsDB = nil
        local catchZone = { ["Stranglethorn Vale"] = { [ROCKSCALE_ID] = { count = 1, first = NOW, last = NOW } } }
        _G.MehloFishing_GetCatches = function(_) return catchZone end

        marketNs.db = {
            version = 1,
            prices = {},
            settings = { vendor = true },
        }

        _G._tooltipCalls = {}
        Tooltip.OnItemTooltip(_G.GameTooltip, { id = ROCKSCALE_ID, lines = {} })
        local calls = _G._tooltipCalls or {}
        _G._tooltipCalls = nil

        local texts = {}
        for _, call in ipairs(calls) do
            for _, arg in ipairs(call.args) do
                if type(arg) == "string" then
                    texts[#texts + 1] = arg
                    break
                end
            end
        end

        assert(#texts >= 1, "expected at least catch line even without price, got " .. #texts)
        local hasCatch = false
        for _, text in ipairs(texts) do
            if text:find("Caught by you:", 1, true) then
                hasCatch = true
            end
        end
        assert(hasCatch, "catch line must show when only fish data exists")

        restore()
    end)

    restore()
    if not ok then
        error(err, 0)
    end
end,

["tests.TooltipGlueAbsentFishGlobalsShowsOnlyPrice"] = function(ns, assert_eq)
    local savedGlobals = {}
    local globalNames = {
        "MehloSkillsDB", "MehloBagsDB", "MehloFishing_GetCatches",
        "UnitGUID", "time", "C_Item", "_tooltipCalls", "GameTooltip",
    }
    for _, name in ipairs(globalNames) do
        savedGlobals[name] = _G[name]
    end

    local restore = function()
        for _, name in ipairs(globalNames) do
            _G[name] = savedGlobals[name]
        end
    end

    local ok, err = pcall(function()
        _G.time = function() return NOW end
        _G.UnitGUID = function() return OC_GUID end
        _G.C_Item = {
            GetItemInfo = function(id)
                if id == LONGJAW_ID then
                    return "Longjaw Mud Snapper", nil, 1, 1, nil, nil, nil, nil, "", nil, 0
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

        _G.MehloSkillsDB = nil
        _G.MehloBagsDB = nil
        _G.MehloFishing_GetCatches = nil

        marketNs.db = makePriceDB(NOW)

        _G._tooltipCalls = {}
        local hoverOk = pcall(Tooltip.OnItemTooltip, _G.GameTooltip, { id = LONGJAW_ID, lines = {} })
        local calls = _G._tooltipCalls or {}
        _G._tooltipCalls = nil

        assert(hoverOk, "OnItemTooltip must not error with absent fish globals")

        local texts = {}
        for _, call in ipairs(calls) do
            for _, arg in ipairs(call.args) do
                if type(arg) == "string" then
                    texts[#texts + 1] = arg
                    break
                end
            end
        end

        assert(#texts == 1, "expected exactly 1 line (price only), got " .. #texts .. ": " .. texts[1])
        assert(texts[1]:find("Lowest buyout", 1, true), "only line must be Lowest buyout")

        restore()
    end)

    restore()
    if not ok then
        error(err, 0)
    end
end,
}