local _ = ...

-- Load MehloMarket the same way mehlomarket_gear_wins_test.lua does.
local savedCreateFrame = _G.CreateFrame
local savedEnum = _G.Enum
_G.CreateFrame = function()
    return { RegisterEvent = function() end, SetScript = function() end }
end
_G.Enum = nil

local marketNs = {}
for _, file in ipairs({
    "MehloMarket/Data.lua", "MehloMarket/Keep.lua", "MehloMarket/Paths.lua",
    "MehloMarket/Disenchant.lua", "MehloMarket/Scan.lua", "MehloMarket/Tooltip.lua",
}) do
    local chunk = loadfile(file)
    assert(chunk, "cannot load " .. file)
    chunk("MehloMarket", marketNs)
end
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
local Keep = marketNs.Keep
assert(type(Tooltip) == "table")
assert(type(Keep) == "table")

local function pricedDB(now)
    return { version = 1,
        prices = { [2589] = { unit = 200, seen = now - 7200, auctions = 3 },
            [3830] = { unit = 200, seen = now - 60, auctions = 3 },
            [11083] = { unit = 40, seen = now - 60, auctions = 2 },
            [10998] = { unit = 150, seen = now - 60, auctions = 1 },
            [11084] = { unit = 900, seen = now - 60, auctions = 1 } },
        enchanters = { ["guid-enchanter"] = 225 }, settings = { vendor = true } }
end

local NOW = 100000
local P = "Player-6925-"
local ME = P .. "0123ABCD"
local A1 = P .. "11111111"
local A2 = P .. "22222222"
local A3 = P .. "33333333"

-- 4 characters: logged-in has Alchemy 81, Bobby 150, Alan 50, Charlie
-- Tailoring. Skills DB: { version = 1, characters = { [guid] = {...} } }
local function baseDB()
    return { version = 1, characters = {
        [ME] = { name = "Mehlo", faction = "Alliance", level = 14,
            professions = { Alchemy = { skill = 81, max = 150,
                recipes = { { learned = true, recipeID = 2332, name = "Minor Healing Potion" } } } } },
        [A1] = { name = "Bobby", faction = "Alliance", level = 80,
            professions = { Alchemy = { skill = 150, max = 150, recipes = {} } } },
        [A2] = { name = "Alan", faction = "Alliance", level = 70,
            professions = { Alchemy = { skill = 50, max = 150, recipes = {} } } },
        [A3] = { name = "Charlie", faction = "Alliance", level = 60,
            professions = { Tailoring = { skill = 100, max = 150, recipes = {} } } },
    } }
end

local function recipeLines()
    return { { leftText = "Recipe: Minor Magic Resistance Potion" },
        { leftText = "Requires Level 12" }, { leftText = "Requires Alchemy (110)" } }
end

local function recipeLinesKnown()
    return { { leftText = "Recipe: Minor Magic Resistance Potion" },
        { leftText = "Requires Level 12" }, { leftText = "Requires Alchemy (110)" },
        { leftText = "Already known" } }
end

-- Stub client globals, run fn, restore. Pattern like withHandlerWorld in
-- mehlomarket_gear_wins_test.lua, extended for recipe globals.
-- The handler uses itemName from C_Item.GetItemInfo (first return) and
-- no longer calls GetItemSpell for recipe decisions. GetItemSpell stub
-- always returns "Learning", 402265 so the old spell-based path is
-- proven not to do the work.
local function withHandler(specFn, skillDB)
    local names = { "GameTooltip", "C_Item", "time", "UnitGUID",
        "ITEM_SOULBOUND", "ITEM_BIND_ON_EQUIP", "BreakUpLargeNumbers",
        "ITEM_MIN_SKILL", "ITEM_SPELL_KNOWN", "MehloSkillsDB" }
    local saved = {}
    for _, n in ipairs(names) do saved[n] = _G[n] end
    local ok, err = pcall(function()
        local state = { classID = 9, itemName = "Recipe: Minor Magic Resistance Potion" }
        local calls = {}
        local function note(kind, ...) calls[#calls + 1] = { kind = kind, args = { ... } } end
        _G.GameTooltip = { AddLine = function(_, ...) note("AddLine", ...) end,
            AddDoubleLine = function(_, ...) note("AddDoubleLine", ...) end,
            -- The owner starts nil and a test can set state.owner to a
            -- table; Mehlo Bags tags real owners with the guid of the
            -- character whose item the tooltip shows.
            GetOwner = function() return state.owner end }
        -- C_Item.GetItemInfo returns itemName as first value, then nil,
        -- then quality at pos 3, itemLevel at pos 4, equipLoc at pos 9,
        -- sellPrice at pos 11 -- same positions as before.
        _G.C_Item = { GetItemInfo = function()
                return state.itemName, nil, 2, 25, nil, nil, nil, nil, "INVTYPE_CHEST", nil, 50 end,
            GetItemInfoInstant = function() return 3830, "Recipe", "Alchemy", nil, nil, state.classID, 0 end,
            -- GetItemSpell always returns the generic learn spell, proving
            -- the old spell-matching path is not doing the work.
            GetItemSpell = function() return "Learning", 402265 end,
            GetItemLinkByGUID = function() return nil end }
        _G.time = function() return 100000 end
        _G.UnitGUID = function() return ME end
        _G.ITEM_SOULBOUND = "Soulbound"
        _G.ITEM_BIND_ON_EQUIP = "Binds when equipped"
        _G.BreakUpLargeNumbers = function(n) return "N" .. n end
        _G.ITEM_MIN_SKILL = "Requires %s (%d)"
        _G.ITEM_SPELL_KNOWN = "Already known"
        _G.MehloSkillsDB = skillDB and skillDB() or baseDB()
        marketNs.db = pricedDB(NOW)
        local function run(data) calls = {}; Tooltip.OnItemTooltip(_G.GameTooltip, data); return calls end
        specFn(run, state)
    end)
    for _, n in ipairs(names) do _G[n] = saved[n] end
    marketNs.db = nil
    _G.MehloSkillsDB = nil
    assert(ok, err)
end

local function texts(calls)
    local found = {}
    for _, c in ipairs(calls) do for _, a in ipairs(c.args) do if type(a) == "string" then found[#found + 1] = a end end end
    return found
end

local function has(list, needle)
    for _, t in ipairs(list) do if string.find(t, needle, 1, true) then return true end end
    return false
end

local tests = {}

-- Case 1: Logged-in char has Alchemy 81 (below 110), not learned.
function tests.RecipeLearnKeepLoggedInChar(ns, assert_eq)
    withHandler(function(run)
        local calls = run({ id = 3830, lines = recipeLines() })
        local list = texts(calls)
        assert_eq(has(list, "keep it to learn at Alchemy 110"), true)
        assert_eq(has(list, "auction it"), false)
        assert_eq(has(list, "Vendor:"), true)
        assert_eq(has(list, "Lowest buyout"), true)
    end)
end

-- Case 2: Logged-in char has Alchemy 150, not learned: skill meets the
-- requirement, so the holder can use it now.
function tests.RecipeLearnKeepLoggedInHighSkill(ns, assert_eq)
    withHandler(function(run)
        local calls = run({ id = 3830, lines = recipeLines() })
        local list = texts(calls)
        assert_eq(has(list, "use it to learn at Alchemy 110"), true)
    end, function()
        local db = baseDB(); db.characters[ME].professions.Alchemy.skill = 150; return db
    end)
end

-- Case 3: Only an alt has Alchemy (logged-in has Tailoring).
function tests.RecipeLearnSendToAlt(ns, assert_eq)
    withHandler(function(run)
        local calls = run({ id = 3830, lines = recipeLines() })
        local list = texts(calls)
        assert_eq(has(list, "send it to Bobby to learn at Alchemy 110"), true)
        assert_eq(has(list, "auction it"), false)
    end, function()
        local db = baseDB(); db.characters[ME].professions = { Tailoring = { skill = 50, max = 150, recipes = {} } }; return db
    end)
end

-- Case 4: Alt send blocked when the item is bound.
function tests.RecipeLearnSendBlockedByBind(ns, assert_eq)
    withHandler(function(run)
        local lines = { { leftText = "Soulbound" }, { leftText = "Recipe: Minor Magic Resistance Potion" },
            { leftText = "Requires Level 12" }, { leftText = "Requires Alchemy (110)" } }
        local calls = run({ id = 3830, lines = lines })
        local list = texts(calls)
        assert_eq(has(list, "learn"), false)
        assert_eq(has(list, "auction it"), false)
    end, function()
        local db = baseDB(); db.characters[ME].professions = { Tailoring = { skill = 50, max = 150, recipes = {} } }; return db
    end)
end

-- Case 5: Two alts: higher skill wins; equal skill name ascending.
function tests.RecipeLearnSendHigherSkillAltWins(ns, assert_eq)
    withHandler(function(run)
        local calls = run({ id = 3830, lines = recipeLines() })
        local list = texts(calls)
        assert_eq(has(list, "send it to Bobby to learn at Alchemy 110"), true)
    end, function()
        local db = baseDB(); db.characters[ME].professions = { Tailoring = { skill = 50, max = 150, recipes = {} } }; return db
    end)
end

function tests.RecipeLearnSendEqualSkillNameAscending(ns, assert_eq)
    -- Two runs: one where Alan has the lower guid, one where Alan has the higher guid.
    -- Bobby (Alchemy 100) and Alan (Alchemy 100) both qualify; Alan sorts before Bobby
    -- on name.
    local function runWithOrder(alansGuid, bobbysGuid)
        withHandler(function(run)
            local calls = run({ id = 3830, lines = recipeLines() })
            local list = texts(calls)
            assert_eq(has(list, "send it to Alan to learn at Alchemy 110"), true)
        end, function()
            local db = baseDB(); db.characters[ME].professions = { Tailoring = { skill = 50, max = 150, recipes = {} } }
            db.characters[A1] = nil; db.characters[A2] = nil
            db.characters[bobbysGuid] = { name = "Bobby", faction = "Alliance", level = 80,
                professions = { Alchemy = { skill = 100, max = 150, recipes = {} } } }
            db.characters[alansGuid] = { name = "Alan", faction = "Alliance", level = 70,
                professions = { Alchemy = { skill = 100, max = 150, recipes = {} } } }
            db.characters[A3] = { name = "Charlie", faction = "Alliance", level = 60,
                professions = { Tailoring = { skill = 100, max = 150, recipes = {} } } }
            return db
        end)
    end
    runWithOrder("Player-6925-11111111", "Player-6925-22222222")
    runWithOrder("Player-6925-22222222", "Player-6925-11111111")
end

-- Case 6: Already known line.
function tests.RecipeRequirementReturnsKnownForAlreadyKnownLine(ns, assert_eq)
    local s1, s2 = _G.ITEM_MIN_SKILL, _G.ITEM_SPELL_KNOWN
    _G.ITEM_MIN_SKILL = "Requires %s (%d)"; _G.ITEM_SPELL_KNOWN = "Already known"
    local req, known = Tooltip.RecipeRequirement(recipeLinesKnown())
    _G.ITEM_MIN_SKILL = s1; _G.ITEM_SPELL_KNOWN = s2
    assert_eq(req ~= nil, true); assert_eq(req.prof, "Alchemy"); assert_eq(req.skill, 110); assert_eq(known, true)
end

function tests.RecipeLearnAlreadyKnownShowsAuction(ns, assert_eq)
    withHandler(function(run)
        local calls = run({ id = 3830, lines = recipeLinesKnown() })
        local list = texts(calls)
        assert_eq(has(list, "auction it"), true); assert_eq(has(list, "learn"), false)
    end)
end

-- Case 7: Nobody has the profession.
function tests.RecipeLearnNobodyHasProfession(ns, assert_eq)
    withHandler(function(run)
        local calls = run({ id = 3830, lines = recipeLines() })
        local list = texts(calls)
        assert_eq(has(list, "auction it"), true); assert_eq(has(list, "learn"), false)
    end, function()
        local db = baseDB()
        for _, g in ipairs({ ME, A1, A2, A3 }) do
            db.characters[g].professions = { Tailoring = { skill = 50, max = 150, recipes = {} } }
        end
        return db
    end)
end

-- Case 8: Char with learned recipe (by name, not by spell id) is skipped.
-- A saved entry with recipeID different from 402265 and matching name
-- counts as learned.
function tests.RecipeLearnSkipsAltWithLearnedRecipeByName(ns, assert_eq)
    withHandler(function(run)
        local calls = run({ id = 3830, lines = recipeLines() })
        local list = texts(calls)
        assert_eq(has(list, "send it to Alan to learn at Alchemy 110"), true)
    end, function()
        local db = baseDB()
        db.characters[A1].professions.Alchemy.recipes = {
            { learned = true, recipeID = 9999, name = "Minor Magic Resistance Potion" } }
        db.characters[ME].professions = { Tailoring = { skill = 50, max = 150, recipes = {} } }
        return db
    end)
end

-- A saved entry with the same name but different recipeID still counts
-- as learned (name matching, not id matching).
function tests.RecipeLearnSkipsAltWithLearnedRecipeSameNameDifferentId(ns, assert_eq)
    withHandler(function(run)
        local calls = run({ id = 3830, lines = recipeLines() })
        local list = texts(calls)
        assert_eq(has(list, "send it to Alan to learn at Alchemy 110"), true)
    end, function()
        local db = baseDB()
        db.characters[A1].professions.Alchemy.recipes = {
            { learned = true, recipeID = 1234, name = "Minor Magic Resistance Potion" } }
        db.characters[ME].professions = { Tailoring = { skill = 50, max = 150, recipes = {} } }
        return db
    end)
end

-- A saved entry with recipeID = 402265 (the generic learn spell id) and
-- a different name does NOT count as learned. The alt is then sent the
-- item.
function tests.RecipeLearnDoesNotSkipAltWithWrongNameAndGenericSpellId(ns, assert_eq)
    withHandler(function(run)
        local calls = run({ id = 3830, lines = recipeLines() })
        local list = texts(calls)
        assert_eq(has(list, "send it to Bobby to learn at Alchemy 110"), true)
    end, function()
        local db = baseDB()
        db.characters[A1].professions.Alchemy.recipes = {
            { learned = true, recipeID = 402265, name = "Wrong Potion" } }
        db.characters[ME].professions = { Tailoring = { skill = 50, max = 150, recipes = {} } }
        return db
    end)
end

function tests.RecipeLearnSkipsLoggedInWithLearnedRecipe(ns, assert_eq)
    withHandler(function(run)
        local calls = run({ id = 3830, lines = recipeLines() })
        local list = texts(calls)
        assert_eq(has(list, "send it to Bobby to learn at Alchemy 110"), true)
    end, function()
        local db = baseDB()
        db.characters[ME].professions.Alchemy.recipes = {
            { learned = true, recipeID = 9999, name = "Minor Magic Resistance Potion" } }
        return db
    end)
end

-- Case 9: settings.keep = false; settings.advice = false.
function tests.RecipeLearnKeepSettingOffReturnsNil(ns, assert_eq)
    local s1, s2 = _G.ITEM_MIN_SKILL, _G.ITEM_SPELL_KNOWN
    _G.ITEM_MIN_SKILL = "Requires %s (%d)"; _G.ITEM_SPELL_KNOWN = "Already known"
    local db = pricedDB(NOW); db.settings.keep = false
    local result = Tooltip.RecipeVerdict(db, 3830, ME, "unbound", baseDB(), recipeLines(),
        { classID = 9, itemName = "Recipe: Minor Magic Resistance Potion" })
    _G.ITEM_MIN_SKILL = s1; _G.ITEM_SPELL_KNOWN = s2
    assert_eq(result, nil)
end

function tests.RecipeLearnKeepSettingOffShowsAuctionInHandler(ns, assert_eq)
    withHandler(function(run)
        marketNs.db.settings.keep = false
        local calls = run({ id = 3830, lines = recipeLines() })
        local list = texts(calls)
        assert_eq(has(list, "auction it"), true); assert_eq(has(list, "learn"), false)
    end)
end

function tests.RecipeLearnAdviceSettingOffHidesLine(ns, assert_eq)
    withHandler(function(run)
        marketNs.db.settings.advice = false
        local calls = run({ id = 3830, lines = recipeLines() })
        local list = texts(calls)
        assert_eq(has(list, "Mehlo:"), false); assert_eq(has(list, "Vendor:"), true)
    end)
end

function tests.RecipeLearnAdviceSettingOffMatchesKeepVerdictBehavior(ns, assert_eq)
    local db = pricedDB(NOW); db.settings.advice = false; local info = { vendor = 50 }
    local lv = Tooltip.MarketLines(db, 2589, info, NOW, nil, nil, nil, { keep = { kind = "learnkeep", prof = "Alchemy", skill = 110 } })
    local kv = Tooltip.MarketLines(db, 2589, info, NOW, nil, nil, nil, { keep = { kind = "keep", make = "Elixir" } })
    assert_eq(#lv, #kv)
    for i = 1, #lv do assert_eq(lv[i].text, kv[i].text) end
end

-- Case 10: nil, version 2, garbage: no throw, unchanged.
function tests.RecipeLearnNilSkillsDBShowsAuction(ns, assert_eq)
    withHandler(function(run)
        _G.MehloSkillsDB = nil
        local calls = run({ id = 3830, lines = recipeLines() })
        local list = texts(calls)
        assert_eq(has(list, "auction it"), true); assert_eq(has(list, "learn"), false)
    end)
end

function tests.RecipeLearnVersion2SkillsDBShowsAuction(ns, assert_eq)
    withHandler(function(run)
        _G.MehloSkillsDB = { version = 2, characters = {} }
        local calls = run({ id = 3830, lines = recipeLines() })
        local list = texts(calls)
        assert_eq(has(list, "auction it"), true); assert_eq(has(list, "learn"), false)
    end)
end

function tests.RecipeLearnGarbageSkillsDBDoesNotThrow(ns, assert_eq)
    withHandler(function(run)
        _G.MehloSkillsDB = "garbage string"
        local calls = run({ id = 3830, lines = recipeLines() })
        local list = texts(calls)
        assert_eq(has(list, "auction it"), true)
    end)
end

-- Case 11: Trade good (classID 7) unchanged. Existing Keep.Verdict works.
function tests.RecipeLearnOrdinaryTradeGoodUnchanged(ns, assert_eq)
    withHandler(function(run, state)
        state.classID = 7
        local calls = run({ id = 3830, lines = recipeLines() })
        local list = texts(calls)
        assert_eq(has(list, "auction it"), true); assert_eq(has(list, "learn"), false)
    end)
end

function tests.RecipeRequirementWithMissingGlobalsReturnsNilFalse(ns, assert_eq)
    local s1, s2 = _G.ITEM_MIN_SKILL, _G.ITEM_SPELL_KNOWN
    _G.ITEM_MIN_SKILL = nil; _G.ITEM_SPELL_KNOWN = nil
    local req, known = Tooltip.RecipeRequirement(recipeLines())
    _G.ITEM_MIN_SKILL = s1; _G.ITEM_SPELL_KNOWN = s2
    assert_eq(req, nil); assert_eq(known, false)
end

function tests.RecipeLearnExistingKeepVerdictWorks(ns, assert_eq)
    local savedPaths = marketNs.Paths
    marketNs.Paths = { entries = { { prof = "Tailoring", out = 2996, from = 1, to = 43, r = { { id = 2589, n = 2 } } } } }
    local skillsDB = {
        version = 1,
        characters = {
            ["Player-6925-AAAA0001"] = {
                name = "Logger",
                faction = "Alliance",
                professions = { Leatherworking = { skill = 50, max = 300, recipes = {} } },
            },
            ["Player-6925-AAAA0002"] = {
                name = "Tailor",
                faction = "Alliance",
                professions = { Tailoring = { skill = 10, max = 300, recipes = { { out = 2996, learned = true, r = { { id = 2589, qty = 2 } }, diff = 0 } } } },
            },
        },
    }
    local result = Tooltip.KeepVerdict(pricedDB(NOW), 2589, "Player-6925-AAAA0001", "unbound", skillsDB, nil,
        function(id) if id == 2996 then return "Bolt of Linen Cloth" end; return nil end)
    marketNs.Paths = savedPaths
    assert_eq(type(result), "table"); assert_eq(result.kind, "send"); assert_eq(result.to, "Tailor")
    local recipeVerdict = Tooltip.RecipeVerdict(pricedDB(NOW), 2589, "Player-6925-AAAA0001", "unbound", skillsDB, {},
        { classID = 7, itemName = "Recipe: X" })
    assert_eq(recipeVerdict, nil)
end

-- Case 12: Non-English format.
function tests.RecipeRequirementParsesNonEnglish(ns, assert_eq)
    local s1, s2 = _G.ITEM_MIN_SKILL, _G.ITEM_SPELL_KNOWN
    _G.ITEM_MIN_SKILL = "Benoetigt %s (%d)"; _G.ITEM_SPELL_KNOWN = "Bereits bekannt"
    local req, known = Tooltip.RecipeRequirement({ { leftText = "Rezept: Kleinere Magieresistanz" },
        { leftText = "Benoetigt Alchemie (110)" }, { leftText = "Bereits bekannt" } })
    _G.ITEM_MIN_SKILL = s1; _G.ITEM_SPELL_KNOWN = s2
    assert_eq(req ~= nil, true); assert_eq(req.prof, "Alchemie"); assert_eq(req.skill, 110); assert_eq(known, true)
end

function tests.RecipeRequirementNonEnglishDoesNotMatchEnglishLine(ns, assert_eq)
    local s1 = _G.ITEM_MIN_SKILL
    _G.ITEM_MIN_SKILL = "Benoetigt %s (%d)"
    local req, known = Tooltip.RecipeRequirement(recipeLines())
    _G.ITEM_MIN_SKILL = s1
    assert_eq(req, nil); assert_eq(known, false)
end

-- Case 13: Class check.
function tests.TooltipRecipeVerdictRequiresClassNine(ns, assert_eq)
    local s1, s2 = _G.ITEM_MIN_SKILL, _G.ITEM_SPELL_KNOWN
    _G.ITEM_MIN_SKILL = "Requires %s (%d)"; _G.ITEM_SPELL_KNOWN = "Already known"
    local result = Tooltip.RecipeVerdict(pricedDB(NOW), 3830, ME, "unbound", baseDB(), recipeLines(),
        { classID = 9, itemName = "Recipe: Minor Magic Resistance Potion" })
    _G.ITEM_MIN_SKILL = s1; _G.ITEM_SPELL_KNOWN = s2
    assert_eq(type(result), "table"); assert_eq(result.kind, "learnkeep"); assert_eq(result.prof, "Alchemy"); assert_eq(result.skill, 110)
end

function tests.TooltipRecipeVerdictClassSevenReturnsNil(ns, assert_eq)
    local s1, s2 = _G.ITEM_MIN_SKILL, _G.ITEM_SPELL_KNOWN
    _G.ITEM_MIN_SKILL = "Requires %s (%d)"; _G.ITEM_SPELL_KNOWN = "Already known"
    local result = Tooltip.RecipeVerdict(pricedDB(NOW), 3830, ME, "unbound", baseDB(), recipeLines(),
        { classID = 7, itemName = "Recipe: Minor Magic Resistance Potion" })
    _G.ITEM_MIN_SKILL = s1; _G.ITEM_SPELL_KNOWN = s2
    assert_eq(result, nil)
end

function tests.TooltipRecipeVerdictNilClassReturnsNil(ns, assert_eq)
    local s1, s2 = _G.ITEM_MIN_SKILL, _G.ITEM_SPELL_KNOWN
    _G.ITEM_MIN_SKILL = "Requires %s (%d)"; _G.ITEM_SPELL_KNOWN = "Already known"
    local result = Tooltip.RecipeVerdict(pricedDB(NOW), 3830, ME, "unbound", baseDB(), recipeLines(), {})
    _G.ITEM_MIN_SKILL = s1; _G.ITEM_SPELL_KNOWN = s2
    assert_eq(result, nil)
end

function tests.TooltipRecipeVerdictNoRecipeRequirementReturnsNil(ns, assert_eq)
    local s1, s2 = _G.ITEM_MIN_SKILL, _G.ITEM_SPELL_KNOWN
    _G.ITEM_MIN_SKILL = "Requires %s (%d)"; _G.ITEM_SPELL_KNOWN = "Already known"
    local result = Tooltip.RecipeVerdict(pricedDB(NOW), 3830, ME, "unbound", baseDB(),
        { { leftText = "Recipe: Foo" }, { leftText = "Requires Level 12" } },
        { classID = 9, itemName = "Recipe: Foo" })
    _G.ITEM_MIN_SKILL = s1; _G.ITEM_SPELL_KNOWN = s2
    assert_eq(result, nil)
end

function tests.TooltipRecipeVerdictGarbageSkillsDBDoesNotThrow(ns, assert_eq)
    local s1, s2 = _G.ITEM_MIN_SKILL, _G.ITEM_SPELL_KNOWN
    _G.ITEM_MIN_SKILL = "Requires %s (%d)"; _G.ITEM_SPELL_KNOWN = "Already known"
    local ok, result = pcall(Tooltip.RecipeVerdict, pricedDB(NOW), 3830, ME, "unbound",
        "garbage", recipeLines(), { classID = 9, itemName = "Recipe: X" })
    _G.ITEM_MIN_SKILL = s1; _G.ITEM_SPELL_KNOWN = s2
    assert_eq(ok, true); assert_eq(result, nil)
end

-- MarketLines rendering.
function tests.MarketLinesLearnKeepRendersCorrectly(ns, assert_eq)
    local lines = Tooltip.MarketLines(pricedDB(NOW), 2589, { vendor = 50 }, NOW, nil, nil, nil,
        { keep = { kind = "learnkeep", prof = "Alchemy", skill = 110 } })
    local last = lines[#lines]
    assert_eq(last.text, "Mehlo: keep it to learn at Alchemy 110")
    assert_eq(last.r, 1); assert_eq(last.g, 0.82); assert_eq(last.b, 0)
end

function tests.MarketLinesLearnSendRendersCorrectly(ns, assert_eq)
    local lines = Tooltip.MarketLines(pricedDB(NOW), 2589, { vendor = 50 }, NOW, nil, nil, nil,
        { keep = { kind = "learnsend", to = "Bobby", prof = "Alchemy", skill = 110 } })
    local last = lines[#lines]
    assert_eq(last.text, "Mehlo: send it to Bobby to learn at Alchemy 110")
    assert_eq(last.r, 1); assert_eq(last.g, 0.82); assert_eq(last.b, 0)
end

-- Keep.RecipeVerdict pure function tests.
-- ctx uses taughtName (replaces spellID and spellName).
function tests.KeepRecipeVerdictLoggedInKeep(ns, assert_eq)
    local snapshot = Keep.Snapshot(baseDB())
    local result = Keep.RecipeVerdict(snapshot, { prof = "Alchemy", skill = 110 },
        { playerGUID = ME, bind = "unbound", taughtName = "Minor Magic Resistance Potion" })
    assert_eq(type(result), "table"); assert_eq(result.kind, "learnkeep"); assert_eq(result.prof, "Alchemy"); assert_eq(result.skill, 110)
end

function tests.KeepRecipeVerdictNilSnapshotReturnsNil(ns, assert_eq)
    local result = Keep.RecipeVerdict(nil, { prof = "Alchemy", skill = 110 },
        { playerGUID = ME, bind = "unbound", taughtName = "Minor Magic Resistance Potion" })
    assert_eq(result, nil)
end

-- Tooltip.RecipeRequirement pure function tests.
function tests.RecipeRequirementReturnsReqAndKnown(ns, assert_eq)
    local s1, s2 = _G.ITEM_MIN_SKILL, _G.ITEM_SPELL_KNOWN
    _G.ITEM_MIN_SKILL = "Requires %s (%d)"; _G.ITEM_SPELL_KNOWN = "Already known"
    local req, known = Tooltip.RecipeRequirement(recipeLines())
    _G.ITEM_MIN_SKILL = s1; _G.ITEM_SPELL_KNOWN = s2
    assert_eq(req ~= nil, true); assert_eq(req.prof, "Alchemy"); assert_eq(req.skill, 110); assert_eq(known, false)
end

function tests.RecipeRequirementReturnsNilForNoMatch(ns, assert_eq)
    local s1 = _G.ITEM_MIN_SKILL
    _G.ITEM_MIN_SKILL = "Requires %s (%d)"
    local req, known = Tooltip.RecipeRequirement({ { leftText = "Random" }, { leftText = "Foo" } })
    _G.ITEM_MIN_SKILL = s1
    assert_eq(req, nil); assert_eq(known, false)
end

-- TaughtName tests.
-- Returns text after the first colon, trimming trailing spaces.
function tests.TaughtNameReturnsTextAfterColon(ns, assert_eq)
    local result = Tooltip.TaughtName("Recipe: Minor Magic Resistance Potion")
    assert_eq(result, "Minor Magic Resistance Potion")
end

-- "Plans: Foo: Bar" gives "Foo: Bar" (only first colon splits).
function tests.TaughtNameOnlyFirstColon(ns, assert_eq)
    local result = Tooltip.TaughtName("Plans: Foo: Bar")
    assert_eq(result, "Foo: Bar")
end

-- No colon returns nil.
function tests.TaughtNameNoColonReturnsNil(ns, assert_eq)
    local result = Tooltip.TaughtName("Minor Magic Resistance Potion")
    assert_eq(result, nil)
end

-- "Recipe:" with nothing after returns nil.
function tests.TaughtNameColonOnlyReturnsNil(ns, assert_eq)
    local result = Tooltip.TaughtName("Recipe:")
    assert_eq(result, nil)
end

-- "Recipe:   " with only spaces after colon returns nil.
function tests.TaughtNameSpacesOnlyAfterColonReturnsNil(ns, assert_eq)
    local result = Tooltip.TaughtName("Recipe:   ")
    assert_eq(result, nil)
end

-- Non-string argument returns nil.
function tests.TaughtNameNonStringReturnsNil(ns, assert_eq)
    local result = Tooltip.TaughtName(123)
    assert_eq(result, nil)
end

-- Nil argument returns nil.
function tests.TaughtNameNilReturnsNil(ns, assert_eq)
    local result = Tooltip.TaughtName(nil)
    assert_eq(result, nil)
end

-- an item name without a colon has no taught name
function tests.TaughtNameNoColonInShowtooltip(ns, assert_eq)
    local result = Tooltip.TaughtName("Minor Magic Resistance Potion Formula")
    assert_eq(result, nil)
end

-- New handler test: alt (only alt, logged-in char has Tailoring) with a
-- learned saved recipe named "Minor Magic Resistance Potion": the
-- handler shows NO "send it to" line and the advice is "auction it".
function tests.RecipeLearnAltWithLearnedRecipeShowsAuction(ns, assert_eq)
    withHandler(function(run)
        local calls = run({ id = 3830, lines = recipeLines() })
        local list = texts(calls)
        assert_eq(has(list, "send it to"), false)
        assert_eq(has(list, "auction it"), true)
    end, function()
        local db = baseDB()
        db.characters[ME].professions = { Tailoring = { skill = 50, max = 150, recipes = {} } }
        db.characters[A2].professions = { Tailoring = { skill = 50, max = 150, recipes = {} } }
        db.characters[A1].professions.Alchemy.recipes = {
            { learned = true, recipeID = 9999, name = "Minor Magic Resistance Potion" } }
        return db
    end)
end

-- The same alt without it learned: send line shows.
function tests.RecipeLearnAltWithoutLearnedSendsToAlt(ns, assert_eq)
    withHandler(function(run)
        local calls = run({ id = 3830, lines = recipeLines() })
        local list = texts(calls)
        assert_eq(has(list, "send it to Bobby to learn at Alchemy 110"), true)
    end, function()
        local db = baseDB()
        db.characters[ME].professions = { Tailoring = { skill = 50, max = 150, recipes = {} } }
        return db
    end)
end

-- Item name with no colon (not a recipe name pattern) and an alt who has
-- learned it: same as today's permissive rule, a send line shows.
-- When taughtName is nil (no colon parsed), no character is judged as
-- having learned it, so the send-to-alt path still applies.
function tests.RecipeLearnNoColonNameAltLearnedSendsToAlt(ns, assert_eq)
    withHandler(function(run, state)
        state.itemName = "Minor Magic Resistance Potion Formula"
        local calls = run({ id = 3830, lines = recipeLines() })
        local list = texts(calls)
        assert_eq(has(list, "send it to Bobby to learn at Alchemy 110"), true)
    end, function()
        local db = baseDB()
        db.characters[ME].professions = { Tailoring = { skill = 50, max = 150, recipes = {} } }
        db.characters[A1].professions.Alchemy.recipes = {
            { learned = true, recipeID = 9999, name = "Minor Magic Resistance Potion Formula" } }
        return db
    end)
end

-- The logged-in character has it learned in Skills data by name: skipped
-- (existing test adapted).
-- The logged-in char has Alchemy and matches by name -> skip, send to
-- next alt.
function tests.RecipeLearnLoggedInHasItLearnedByNameSkipsToAlt(ns, assert_eq)
    withHandler(function(run)
        local calls = run({ id = 3830, lines = recipeLines() })
        local list = texts(calls)
        assert_eq(has(list, "send it to Bobby to learn at Alchemy 110"), true)
    end, function()
        local db = baseDB()
        db.characters[ME].professions.Alchemy.recipes = {
            { learned = true, recipeID = 1234, name = "Minor Magic Resistance Potion" } }
        return db
    end)
end

-- Two alts, the higher-skill one has learned it by name: the lower-skill
-- one is chosen.
function tests.RecipeLearnTwoAltsHigherSkillLearnedLowerSkillChosen(ns, assert_eq)
    withHandler(function(run)
        local calls = run({ id = 3830, lines = recipeLines() })
        local list = texts(calls)
        assert_eq(has(list, "send it to Alan to learn at Alchemy 110"), true)
    end, function()
        local db = baseDB()
        db.characters[ME].professions = { Tailoring = { skill = 50, max = 150, recipes = {} } }
        -- Bobby (Alchemy 150) has learned it; Alan (Alchemy 50) has not.
        db.characters[A1].professions.Alchemy.recipes = {
            { learned = true, recipeID = 9999, name = "Minor Magic Resistance Potion" } }
        return db
    end)
end

-- The tooltip owner carries the holder's guid: the advice judges the
-- character holding the item, not the one at the keyboard. Here the
-- logged-in character has no Alchemy, but the holder (Bobby) does at
-- 150, above the requirement, so the line says "use it" and never
-- suggests sending the item to the character already holding it.
function tests.RecipeLearnKeepJudgesHolderNotLoggedIn(ns, assert_eq)
    withHandler(function(run, state)
        state.owner = { holderGUID = A1 }
        local calls = run({ id = 3830, lines = recipeLines() })
        local list = texts(calls)
        assert_eq(has(list, "use it to learn at Alchemy 110"), true)
        assert_eq(has(list, "send it to"), false)
    end, function()
        local db = baseDB(); db.characters[ME].professions = { Tailoring = { skill = 50, max = 150, recipes = {} } }; return db
    end)
end

-- The same world without the holder field: the tooltip behaves as the
-- logged-in character, who has no Alchemy, so the recipe is sent to an
-- alt.
function tests.RecipeLearnWithoutHolderFieldUsesLoggedIn(ns, assert_eq)
    withHandler(function(run, state)
        state.owner = { something = 1 }
        local calls = run({ id = 3830, lines = recipeLines() })
        local list = texts(calls)
        assert_eq(has(list, "send it to Bobby to learn at Alchemy 110"), true)
    end, function()
        local db = baseDB(); db.characters[ME].professions = { Tailoring = { skill = 50, max = 150, recipes = {} } }; return db
    end)
end

-- An owner whose holderGUID read raises still draws the tooltip and
-- behaves as the logged-in character (Alchemy 81, below the
-- requirement), so the recipe is kept.
function tests.RecipeLearnErroringOwnerFallsBackToLoggedIn(ns, assert_eq)
    withHandler(function(run, state)
        state.owner = setmetatable({}, {
            __index = function(_, key)
                if key == "holderGUID" then error("broken owner", 0) end
                return nil
            end,
        })
        local calls = run({ id = 3830, lines = recipeLines() })
        local list = texts(calls)
        assert_eq(has(list, "keep it to learn at Alchemy 110"), true)
        assert_eq(has(list, "Vendor:"), true)
    end)
end

return tests