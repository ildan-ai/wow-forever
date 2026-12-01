-- Talent scan tests for MehloSkills Scan.lua. Loads Data.lua, Scan.lua
-- and Rotations.lua into a fresh namespace. CreateFrame is stubbed for
-- load-time wiring; the talent-specific wiring tests use a fresh frame.

local ns = {}

local dataChunk = loadfile("MehloSkills/Data.lua")
assert(dataChunk, "cannot load MehloSkills/Data.lua")
dataChunk("MehloSkills", ns)
local Skills = ns.Skills
assert(type(Skills) == "table", "Data.lua did not define ns.Skills")

-- Stub CreateFrame to capture the events and OnEvent handler, matching
-- what tests/mehloskills_test.lua does.
local frameCalls = { events = {}, scripts = {} }
_G.CreateFrame = function()
    return {
        RegisterEvent = function(_, event)
            frameCalls.events[#frameCalls.events + 1] = event
        end,
        SetScript = function(_, script, handler)
            frameCalls.scripts[script] = handler
        end,
    }
end

local scanChunk = loadfile("MehloSkills/Scan.lua")
assert(scanChunk, "cannot load MehloSkills/Scan.lua")
scanChunk("MehloSkills", ns)
local Scan = ns.Scan
assert(type(Scan) == "table", "Scan.lua did not define ns.Scan")

local rotChunk = loadfile("MehloSkills/Rotations.lua")
assert(rotChunk, "cannot load MehloSkills/Rotations.lua")
rotChunk("MehloSkills", ns)
local rotations = ns.Rotations
assert(type(rotations) == "table", "Rotations.lua did not define ns.Rotations")

-- Tree order: Arcane=1, Fire=2, Frost=3 with group ids 101, 102, 103.
local GROUP_IDS = { 101, 102, 103 }

-- Full fake trait api: three groups, spent points 30, 5, 0.
-- The fake GetGroupCurrencyInfo returns entries only for groups with
-- spent > 0, each carrying traitNodeGroupID, matching the real API.
local function fullTraitApi()
    return {
        GetActiveSpecGroup = function() return 1 end,
        GetCombatConfigIDForSpecGroup = function() return 42 end,
        GetConfigInfo = function() return { treeIDs = { 7 } } end,
        GetGroupDisplayInfoByTreeID = function()
            return {
                { groupID = 101, displayName = "Arcane", icon = 1 },
                { groupID = 102, displayName = "Fire", icon = 2 },
                { groupID = 103, displayName = "Frost", icon = 3 },
            }
        end,
        GetGroupCurrencyInfo = function(_, groupIDs)
            local result = {}
            -- Only groups with spent > 0 get an entry; group 103 with 0
            -- has no entry and is read as 0 by the caller.
            local points = { [101] = 30, [102] = 5 }
            for _, gid in ipairs(groupIDs) do
                if points[gid] then
                    result[#result + 1] = {
                        traitNodeGroupID = gid,
                        currencyInfos = { { spent = points[gid] } },
                    }
                end
            end
            return result
        end,
    }
end

-- Identity api, no trait functions.
local function identityApi(overrides)
    local api = {
        UnitGUID = function() return "guid-mage" end,
        UnitName = function() return "Mehl", "Oa" end,
        UnitClass = function() return "Mage", "MAGE" end,
        UnitLevel = function() return 12 end,
        time = function() return 500 end,
    }
    if overrides then
        for name, value in pairs(overrides) do
            api[name] = value
        end
    end
    return api
end

local tests = {}

function tests.ReadTalentsOkPath(_, assert_eq)
    local api = fullTraitApi()
    local result = Scan.ReadTalents(api)
    assert_eq(result.status, "ok", "ok status for full trait api")
    assert_eq(result.configID, 42, "configID preserved")
    assert_eq(result.order[1], 101, "first group in order")
    assert_eq(result.order[2], 102, "second group in order")
    assert_eq(result.order[3], 103, "third group in order")
    assert_eq(result.groups[101], 30, "arcane points")
    assert_eq(result.groups[102], 5, "fire points")
    assert_eq(result.groups[103], 0, "frost points (zero default)")
    assert_eq(#result.order, 3, "three groups in order")
end

function tests.ReadTalentsZeroPointsOk(_, assert_eq)
    -- Zero points everywhere is a valid ok result. The API returns an
    -- empty table (no entries at all) when every group has zero points.
    local api = fullTraitApi()
    api.GetGroupCurrencyInfo = function()
        return {}
    end
    local result = Scan.ReadTalents(api)
    assert_eq(result.status, "ok", "zero points is still ok")
    assert_eq(result.groups[101], 0, "zero arcane points")
    assert_eq(result.groups[102], 0, "zero fire points")
    assert_eq(result.groups[103], 0, "zero frost points")
end

function tests.ReadTalentsMissingCurrencyInfosIsUnavailable(_, assert_eq)
    -- When currencyInfos[1] is missing, the whole read is unavailable.
    local api = fullTraitApi()
    api.GetGroupCurrencyInfo = function()
        return {
            { traitNodeGroupID = 101, currencyInfos = {} },
        }
    end
    local result = Scan.ReadTalents(api)
    assert_eq(result.status, "unavailable", "missing currencyInfos[1] is unavailable")
    assert_eq(result.groups, nil, "no groups when unavailable")
end

function tests.ReadTalentsMalformedSpentIsUnavailable(_, assert_eq)
    -- When a spent value is a string (not a number), the whole read is unavailable.
    local api = fullTraitApi()
    api.GetGroupCurrencyInfo = function()
        return {
            { traitNodeGroupID = 101, currencyInfos = { { spent = "not a number" } } },
        }
    end
    local result = Scan.ReadTalents(api)
    assert_eq(result.status, "unavailable", "malformed spent is unavailable")
end

function tests.ReadTalentsMissingGetActiveSpecGroupIsUnsupported(_, assert_eq)
    local api = identityApi()
    -- No trait functions at all means unsupported.
    local result = Scan.ReadTalents(api)
    assert_eq(result.status, "unsupported", "no trait api is unsupported")
    assert_eq(result.configID, nil, "no configID when unsupported")
    assert_eq(result.groups, nil, "no groups when unsupported")
    assert_eq(result.order, nil, "no order when unsupported")
end

function tests.ReadTalentsEachMissingFunctionIsUnsupported(_, assert_eq)
    local names = {
        "GetActiveSpecGroup",
        "GetCombatConfigIDForSpecGroup",
        "GetConfigInfo",
        "GetGroupDisplayInfoByTreeID",
        "GetGroupCurrencyInfo",
    }
    for _, funcName in ipairs(names) do
        local api = fullTraitApi()
        api[funcName] = nil
        local result = Scan.ReadTalents(api)
        assert_eq(result.status, "unsupported",
            "missing " .. funcName .. " is unsupported")
    end
end

function tests.ReadTalentsPcallErrorIsUnavailable(_, assert_eq)
    local api = fullTraitApi()
    api.GetActiveSpecGroup = function() error("taint") end
    local result = Scan.ReadTalents(api)
    assert_eq(result.status, "unavailable", "a thrown error is unavailable")
    assert_eq(result.configID, nil, "no configID when unavailable")
    assert_eq(result.groups, nil, "no groups when unavailable")
end

function tests.ReadTalentsNilConfigIDIsUnavailable(_, assert_eq)
    local api = fullTraitApi()
    api.GetCombatConfigIDForSpecGroup = function() return nil end
    local result = Scan.ReadTalents(api)
    assert_eq(result.status, "unavailable", "nil configID is unavailable")
end

function tests.ReadTalentsNilTreeIDIsUnavailable(_, assert_eq)
    local api = fullTraitApi()
    api.GetConfigInfo = function() return { treeIDs = {} } end
    local result = Scan.ReadTalents(api)
    assert_eq(result.status, "unavailable", "empty treeIDs is unavailable")
end

function tests.ReadTalentsEmptyDisplaysIsUnavailable(_, assert_eq)
    local api = fullTraitApi()
    api.GetGroupDisplayInfoByTreeID = function() return {} end
    local result = Scan.ReadTalents(api)
    assert_eq(result.status, "unavailable", "empty displays is unavailable")
end

function tests.ReadTalentsShortCurrenciesIsUnavailable(_, assert_eq)
    -- A non-table currency entry makes the read unavailable. ({ nil } is
    -- an empty table in Lua, so a string stands in for the bad entry.)
    local api = fullTraitApi()
    api.GetGroupCurrencyInfo = function()
        return { "not a table" }
    end
    local result = Scan.ReadTalents(api)
    assert_eq(result.status, "unavailable", "non-table currency entry is unavailable")
end

-- Real Mage shape: three display groups, one currency entry (only the
-- group with spent points), matching the bug report.
function tests.ReadTalentsRealMageShape(_, assert_eq)
    local api = fullTraitApi()
    -- Override to match the real Mage tree IDs from the bug report.
    api.GetGroupDisplayInfoByTreeID = function()
        return {
            { groupID = 11582, displayName = "Arcane" },
            { groupID = 11594, displayName = "Fire" },
            { groupID = 11601, displayName = "Frost" },
        }
    end
    api.GetGroupCurrencyInfo = function()
        return {
            { traitNodeGroupID = 11582, currencyInfos = { { spent = 5 } } },
        }
    end
    local result = Scan.ReadTalents(api)
    assert_eq(result.status, "ok", "real mage shape is ok")
    assert_eq(result.groups[11582], 5, "real mage arcane points")
    assert_eq(result.groups[11594], 0, "real mage fire points (no entry)")
    assert_eq(result.groups[11601], 0, "real mage frost points (no entry)")
    assert_eq(result.order[1], 11582, "first group in order")
    assert_eq(result.order[2], 11594, "second group in order")
    assert_eq(result.order[3], 11601, "third group in order")
    assert_eq(#result.order, 3, "three groups in order")
end

-- Zero currency entries: every group reads as 0.
-- A points value that is not a whole, non-negative count fails closed.
function tests.ReadTalentsBadSpentValueIsUnavailable(_, assert_eq)
    local bad = { -1, 2.5, 0 / 0, math.huge }
    for i = 1, #bad do
        local api = fullTraitApi()
        local value = bad[i]
        api.GetGroupCurrencyInfo = function()
            return { { traitNodeGroupID = 101, currencyInfos = { { spent = value } } } }
        end
        local result = Scan.ReadTalents(api)
        assert_eq(result.status, "unavailable", "bad spent value " .. i .. " is unavailable")
    end
end

function tests.ReadTalentsZeroCurrencyEntries(_, assert_eq)
    local api = fullTraitApi()
    api.GetGroupCurrencyInfo = function()
        return {}
    end
    local result = Scan.ReadTalents(api)
    assert_eq(result.status, "ok", "zero currency entries is ok")
    assert_eq(result.groups[101], 0, "group 101 is 0")
    assert_eq(result.groups[102], 0, "group 102 is 0")
    assert_eq(result.groups[103], 0, "group 103 is 0")
    assert_eq(#result.order, 3, "three groups in order")
end

-- An entry with a traitNodeGroupID not in the display groups is
-- unrecognized data: unavailable.
function tests.ReadTalentsUnknownTraitNodeGroupID(_, assert_eq)
    local api = fullTraitApi()
    api.GetGroupCurrencyInfo = function()
        return {
            { traitNodeGroupID = 999, currencyInfos = { { spent = 5 } } },
        }
    end
    local result = Scan.ReadTalents(api)
    assert_eq(result.status, "unavailable", "unknown traitNodeGroupID is unavailable")
end

-- Duplicate traitNodeGroupID entries are unrecognized data: unavailable.
function tests.ReadTalentsDuplicateTraitNodeGroupID(_, assert_eq)
    local api = fullTraitApi()
    api.GetGroupCurrencyInfo = function()
        return {
            { traitNodeGroupID = 101, currencyInfos = { { spent = 5 } } },
            { traitNodeGroupID = 101, currencyInfos = { { spent = 3 } } },
        }
    end
    local result = Scan.ReadTalents(api)
    assert_eq(result.status, "unavailable", "duplicate traitNodeGroupID is unavailable")
end

function tests.UpdateTalentsOkSavesWithAt(_, assert_eq)
    local db = { version = 1, characters = {} }
    local api = identityApi()
    api.time = function() return 1000 end
    for name, fn in pairs(fullTraitApi()) do
        api[name] = fn
    end
    Scan.UpdateTalents(db, api)
    local t = db.characters["guid-mage"].talents
    assert_eq(t.status, "ok", "ok status saved")
    assert_eq(t.configID, 42, "configID saved")
    assert_eq(t.groups[101], 30, "group points saved")
    assert_eq(t.order[1], 101, "order saved")
    assert_eq(t.at, 1000, "timestamp saved")
end

function tests.UpdateTalentsUnavailableKeepsLastGoodData(_, assert_eq)
    local db = { version = 1, characters = {} }
    local api = identityApi()
    api.time = function() return 1000 end
    for name, fn in pairs(fullTraitApi()) do
        api[name] = fn
    end
    Scan.UpdateTalents(db, api)
    local t = db.characters["guid-mage"].talents
    assert_eq(t.status, "ok", "first read is ok")

    -- Second read: unavailable (error).
    api.GetActiveSpecGroup = function() error("fail") end
    api.time = function() return 2000 end
    Scan.UpdateTalents(db, api)
    t = db.characters["guid-mage"].talents
    assert_eq(t.status, "unavailable", "second read is unavailable")
    assert_eq(t.configID, 42, "last good configID kept")
    assert_eq(t.groups[101], 30, "last good points kept")
    assert_eq(t.order[1], 101, "last good order kept")
    assert_eq(t.at, 1000, "last good timestamp kept (not the new time)")
end

function tests.UpdateTalentsUnavailableNoHistory(_, assert_eq)
    local db = { version = 1, characters = {} }
    local api = identityApi()
    api.time = function() return 1000 end
    for name, fn in pairs(fullTraitApi()) do
        api[name] = fn
    end
    -- Override after the loop so the error is not overwritten.
    api.GetActiveSpecGroup = function() error("fail") end
    Scan.UpdateTalents(db, api)
    local t = db.characters["guid-mage"].talents
    assert_eq(t.status, "unavailable", "unavailable with no history")
    assert_eq(t.configID, nil, "no configID in history")
    assert_eq(next(t.groups), nil, "empty groups")
    assert_eq(next(t.order), nil, "empty order")
    assert_eq(t.at, nil, "no at in history")
end

function tests.UpdateTalentsUnsupportedDropsPoints(_, assert_eq)
    local db = { version = 1, characters = {} }
    local api = identityApi()
    api.time = function() return 1000 end
    -- No trait functions at all.
    Scan.UpdateTalents(db, api)
    local t = db.characters["guid-mage"].talents
    assert_eq(t.status, "unsupported", "unsupported saved")
    assert_eq(t.configID, nil, "unsupported drops configID")
    assert_eq(t.groups, nil, "unsupported drops groups")
    assert_eq(t.order, nil, "unsupported drops order")
    assert_eq(t.at, nil, "unsupported drops at")
end

function tests.UpdateTalentsUnsupportedOverwritesOldOk(_, assert_eq)
    -- An ok read then an unsupported read: unsupported overwrites.
    local db = { version = 1, characters = {} }
    local api = identityApi()
    api.time = function() return 1000 end
    for name, fn in pairs(fullTraitApi()) do
        api[name] = fn
    end
    Scan.UpdateTalents(db, api)
    local t = db.characters["guid-mage"].talents
    assert_eq(t.status, "ok", "first read is ok")

    -- Now overwrite with unsupported (clear trait functions).
    local api2 = identityApi()
    api2.time = function() return 2000 end
    Scan.UpdateTalents(db, api2)
    t = db.characters["guid-mage"].talents
    assert_eq(t.status, "unsupported", "unsupported overwrites ok")
    assert_eq(t.groups, nil, "groups dropped")
end

function tests.TalentScanSaveLoadRoundTrip(_, assert_eq)
    -- Scan -> save through UpdateTalents -> EnsureDB (sanitizer) -> draw.
    local db = { version = 1, characters = {} }
    local api = identityApi()
    api.time = function() return 1000 end
    for name, fn in pairs(fullTraitApi()) do
        api[name] = fn
    end
    Scan.UpdateTalents(db, api)

    -- Run the sanitizer.
    Skills.EnsureDB(db)
    local t = db.characters["guid-mage"].talents
    assert_eq(t.status, "ok", "ok status survives sanitizer")
    assert_eq(t.configID, 42, "configID survives sanitizer")
    assert_eq(t.groups[101], 30, "arcane points survive")
    assert_eq(t.groups[102], 5, "fire points survive")
    assert_eq(t.groups[103], 0, "frost points survive")
    assert_eq(t.order[1], 101, "order survives sanitizer")
    assert_eq(t.order[2], 102, "order survives sanitizer")
    assert_eq(t.order[3], 103, "order survives sanitizer")
    assert_eq(t.at, 1000, "timestamp survives sanitizer")

    -- Second sanitizer (round trip).
    Skills.EnsureDB(db)
    t = db.characters["guid-mage"].talents
    assert_eq(t.status, "ok", "ok status survives second load")
    assert_eq(t.groups[101], 30, "arcane points survive second load")
end

function tests.TalentScanRotationForSeesPoints(_, assert_eq)
    -- Arcane-heavy fixture (30 Arcane, 5 Fire, 0 Frost) with group order
    -- [101, 102, 103] should select the Arcane build.
    local db = { version = 1, characters = {} }
    local api = identityApi()
    api.time = function() return 1000 end
    for name, fn in pairs(fullTraitApi()) do
        api[name] = fn
    end
    -- Add spell book functions so UpdateSpells reads spells including
    -- Fireball (133), the core step of the Arcane 10-19 band for level 12.
    api.GetNumSpellBookSkillLines = function() return 1 end
    api.GetSpellBookSkillLineInfo = function()
        return { name = "Arcane", iconID = 1, itemIndexOffset = 0,
            numSpellBookItems = 3, isGuild = false, offSpecID = nil }
    end
    local spellSlots = {
        { spellID = 133, name = "Fireball", iconID = 135828, subName = "Rank 2", isPassive = false },
        { spellID = 5143, name = "Arcane Missiles", iconID = 2, subName = "Rank 1", isPassive = false },
        { spellID = 2136, name = "Fire Blast", iconID = 3, subName = "Rank 1", isPassive = false },
    }
    api.GetSpellBookItemInfo = function(slot)
        return spellSlots[slot]
    end
    api.GetSpellLevelLearned = function(id)
        local levels = { [133] = 6, [5143] = 10, [2136] = 10 }
        return levels[id]
    end
    api.SpellBookSpellBank = { Player = 0 }
    Scan.UpdateTalents(db, api)
    Skills.EnsureDB(db)
    Scan.UpdateSpells(db, api)
    local record = db.characters["guid-mage"]

    -- Verify the record has spells so the diagnosis is clear.
    assert_eq(#record.spells, 3, "spells were scanned into the record")
    local result = Skills.RotationFor(record, { rotations = rotations, locale = "enUS" })
    assert_eq(result ~= nil, true, "RotationFor sees the talents")
    assert_eq(result.build.key, "arcane", "arcane-heavy selects arcane build")
    assert_eq(result.how, "auto", "auto-selected")
end

function tests.ProfessionIconRoundTrip(_, assert_eq)
    -- ReadProfessionSkills with an icon -> UpdateProfessionSkills ->
    -- EnsureDB keeps the icon.
    local api = identityApi()
    api.GetProfessions = function() return 1 end
    api.GetProfessionInfo = function()
        return "Tailoring", 134400, 150, 225, 2, 0, 197
    end
    local skills = Scan.ReadProfessionSkills(api)
    assert_eq(#skills, 1, "one profession read")
    assert_eq(skills[1].icon, 134400, "icon captured from ReadProfessionSkills")

    local db = { version = 1, characters = {} }
    Scan.UpdateProfessionSkills(db, api)
    Skills.EnsureDB(db)
    local prof = db.characters["guid-mage"].professions["Tailoring"]
    assert_eq(prof.icon, 134400, "icon survives UpdateProfessionSkills and sanitizer")
    assert_eq(prof.skill, 150, "skill still intact")
    assert_eq(prof.max, 225, "max still intact")

    -- Second EnsureDB (round trip through sanitizer).
    Skills.EnsureDB(db)
    prof = db.characters["guid-mage"].professions["Tailoring"]
    assert_eq(prof.icon, 134400, "icon survives second load")
end

function tests.ProfessionIconFromRecipesRoundTrip(_, assert_eq)
    -- UpdateProfessionRecipes should also capture the icon via
    -- ReadProfessionSkills.
    local api = identityApi()
    api.time = function() return 1000 end
    api.GetBaseProfessionInfo = function()
        return { professionID = 197, professionName = "Tailoring" }
    end
    api.GetAllRecipeIDs = function() return { 3001 } end
    api.GetRecipeInfo = function() return { recipeID = 3001, name = "Linen Belt", learned = true } end
    api.GetProfessions = function() return 1 end
    api.GetProfessionInfo = function()
        return "Tailoring", 134400, 150, 225, 2, 0, 197
    end

    local db = { version = 1, characters = {} }
    Scan.UpdateProfessionRecipes(db, api)
    Skills.EnsureDB(db)
    local prof = db.characters["guid-mage"].professions["Tailoring"]
    assert_eq(prof.icon, 134400, "icon captured from recipe scan path")
    assert_eq(prof.skill, 150, "skill from recipe scan path")
end

function tests.ProfessionIconNilWhenNotNumber(_, assert_eq)
    -- A non-numeric icon is not saved.
    local api = identityApi()
    api.GetProfessions = function() return 1 end
    api.GetProfessionInfo = function()
        return "Tailoring", "icon", 150, 225, 2, 0, 197
    end
    local skills = Scan.ReadProfessionSkills(api)
    assert_eq(skills[1].icon, nil, "string icon is not saved")
end

function tests.WiringRegistersTalentEventsOnKnownClient(_, assert_eq)
    -- The talent events should be in the registration list when the
    -- client knows them (default stub accepts all events).
    local registered = {}
    for _, event in ipairs(frameCalls.events) do
        registered[event] = true
    end
    assert_eq(registered.TRAIT_CONFIG_UPDATED, true,
        "TRAIT_CONFIG_UPDATED registered")
    assert_eq(registered.PLAYER_TALENT_UPDATE, true,
        "PLAYER_TALENT_UPDATE registered")
    assert_eq(registered.ACTIVE_PLAYER_SPECIALIZATION_CHANGED, true,
        "ACTIVE_PLAYER_SPECIALIZATION_CHANGED registered")
end

function tests.WiringTalentEventCallsUpdateTalents(_, assert_eq)
    -- Fire the OnEvent handler with a talent event and verify the
    -- saved record has talents data. Globals are saved, the body
    -- runs under pcall, and globals are restored even on failure.
    local handler = frameCalls.scripts.OnEvent
    assert_eq(type(handler), "function", "OnEvent handler exists")

    local saved = {
        MehloSkillsDB = _G.MehloSkillsDB,
        time = _G.time,
        UnitGUID = _G.UnitGUID,
        UnitName = _G.UnitName,
        UnitClass = _G.UnitClass,
        UnitLevel = _G.UnitLevel,
        C_SpellBook = _G.C_SpellBook,
        C_TradeSkillUI = _G.C_TradeSkillUI,
        C_Timer = _G.C_Timer,
        Enum = _G.Enum,
        C_SpecializationInfo = _G.C_SpecializationInfo,
        C_Traits = _G.C_Traits,
    }

    local ok, err = pcall(function()
        _G.MehloSkillsDB = nil
        _G.time = function() return 2000 end
        _G.UnitGUID = function() return "guid-mage" end
        _G.UnitName = function() return "Mehl", "Oa" end
        _G.UnitClass = function() return "Mage", "MAGE" end
        _G.UnitLevel = function() return 30 end
        _G.C_SpellBook = {}
        _G.C_TradeSkillUI = {}
        _G.C_Timer = { After = function(_, cb) cb() end }
        _G.Enum = { SpellBookSpellBank = { Player = 0 } }

        -- Set up trait api on globals so buildApi picks them up.
        _G.C_SpecializationInfo = {
            GetActiveSpecGroup = function() return 1 end,
            GetCombatConfigIDForSpecGroup = function() return 42 end,
        }
        _G.C_Traits = {
            GetConfigInfo = function() return { treeIDs = { 7 } } end,
            GetGroupDisplayInfoByTreeID = function()
                return { { groupID = 101 }, { groupID = 102 }, { groupID = 103 } }
            end,
            GetGroupCurrencyInfo = function(_, groupIDs)
                local result = {}
                for _, gid in ipairs(groupIDs) do
                    result[#result + 1] = {
                        traitNodeGroupID = gid,
                        currencyInfos = { { spent = 10 } },
                    }
                end
                return result
            end,
        }

        ns.db = nil
        handler(nil, "TRAIT_CONFIG_UPDATED")
        local record = ns.db and ns.db.characters["guid-mage"]

        assert_eq(record ~= nil, true, "record exists after talent event")
        assert_eq(type(record.talents), "table", "talents saved after talent event")
        assert_eq(record.talents.status, "ok", "talents status ok after talent event")
        assert_eq(record.talents.configID, 42, "configID from talent event")
    end)

    _G.time = saved.time
    _G.UnitGUID = saved.UnitGUID
    _G.UnitName = saved.UnitName
    _G.UnitClass = saved.UnitClass
    _G.UnitLevel = saved.UnitLevel
    _G.C_SpellBook = saved.C_SpellBook
    _G.C_TradeSkillUI = saved.C_TradeSkillUI
    _G.C_Timer = saved.C_Timer
    _G.Enum = saved.Enum
    _G.C_SpecializationInfo = saved.C_SpecializationInfo
    _G.C_Traits = saved.C_Traits
    _G.MehloSkillsDB = saved.MehloSkillsDB

    assert(ok, err)
end

function tests.WiringFrameRegisterEventPcallSafe(_, assert_eq)
    -- A frame whose RegisterEvent errors on unknown events still lets
    -- the wiring complete. Build a fresh frame that errors on talent
    -- events.
    local savedCreateFrame = _G.CreateFrame
    local savedEnum = _G.Enum
    _G.CreateFrame = function()
        return {
            RegisterEvent = function(_, event)
                if event == "TRAIT_CONFIG_UPDATED"
                    or event == "PLAYER_TALENT_UPDATE"
                    or event == "ACTIVE_PLAYER_SPECIALIZATION_CHANGED" then
                    error("unknown event: " .. event)
                end
            end,
            SetScript = function() end,
        }
    end
    _G.Enum = nil

    -- Re-load Scan.lua into a fresh ns. The pcall in the wiring should
    -- catch the errors and the file should load without throwing.
    local ns3 = {}
    local ok, err = pcall(function()
        local chunk = loadfile("MehloSkills/Scan.lua")
        assert(chunk, "cannot load MehloSkills/Scan.lua")
        chunk("MehloSkills", ns3)
    end)
    _G.CreateFrame = savedCreateFrame
    _G.Enum = savedEnum
    assert_eq(ok, true,
        "Scan.lua loads even when talent events error on the frame: "
        .. tostring(err))
    assert_eq(type(ns3.Scan), "table", "Scan.ns defined after pcall-safe registration")
end

-- S5 fold: names field (evidence only) in ReadTalents.
function tests.ReadTalentsRecordsNames(_, assert_eq)
    local api = fullTraitApi()
    local result = Scan.ReadTalents(api)
    assert_eq(result.names[101], "Arcane", "names record the displayName for group 101")
    assert_eq(result.names[102], "Fire", "names record the displayName for group 102")
    assert_eq(result.names[103], "Frost", "names record the displayName for group 103")
end

function tests.ReadTalentsEmptyDisplayNameNotInNames(_, assert_eq)
    local api = fullTraitApi()
    api.GetGroupDisplayInfoByTreeID = function()
        return {
            { groupID = 101, displayName = "", icon = 1 },
            { groupID = 102, displayName = "Fire", icon = 2 },
        }
    end
    local result = Scan.ReadTalents(api)
    assert_eq(result.names[101], nil, "empty displayName is not recorded")
    assert_eq(result.names[102], "Fire", "non-empty displayName is recorded")
end

function tests.UpdateTalentsOkSavesNames(_, assert_eq)
    local db = { version = 1, characters = {} }
    local api = identityApi()
    api.time = function() return 1000 end
    for name, fn in pairs(fullTraitApi()) do
        api[name] = fn
    end
    Scan.UpdateTalents(db, api)
    local t = db.characters["guid-mage"].talents
    assert_eq(t.names[101], "Arcane", "names saved by UpdateTalents")
    assert_eq(t.names[102], "Fire", "names saved by UpdateTalents")
end

function tests.TalentNamesSurviveSanitizerRoundTrip(_, assert_eq)
    local db = { version = 1, characters = {} }
    local api = identityApi()
    api.time = function() return 1000 end
    for name, fn in pairs(fullTraitApi()) do
        api[name] = fn
    end
    Scan.UpdateTalents(db, api)
    Skills.EnsureDB(db)
    local t = db.characters["guid-mage"].talents
    assert_eq(t.names[101], "Arcane", "names survive sanitizer")
    assert_eq(t.names[102], "Fire", "names survive sanitizer")
    Skills.EnsureDB(db)
    assert_eq(db.characters["guid-mage"].talents.names[101], "Arcane", "names survive second load")
end

function tests.TalentJunkNamesDropped(_, assert_eq)
    local db = { version = 1, characters = {} }
    local api = identityApi()
    api.time = function() return 1000 end
    for name, fn in pairs(fullTraitApi()) do
        api[name] = fn
    end
    Scan.UpdateTalents(db, api)
    -- Inject a junk name entry.
    db.characters["guid-mage"].talents.names.junk = "Junk"
    Skills.EnsureDB(db)
    local t = db.characters["guid-mage"].talents
    assert_eq(t.names.junk, nil, "non-numeric key dropped")
end

function tests.TalentNamesIgnoredBySelectBuild(_, assert_eq)
    -- names field must never influence build selection.
    -- Arcane-heavy fixture should still select Arcane, even with garbage names.
    local t = { status = "ok", groups = { [101] = 30, [102] = 5, [103] = 0 },
        order = { 101, 102, 103 }, names = { [101] = "Frost", [102] = "Arcane", [103] = "Fire" },
        at = 1000 }
    local build, how = Skills.SelectBuild(rotations.classes.MAGE, t, "auto")
    assert_eq(build.key, "arcane", "names do not affect build selection, still Arcane")
    assert_eq(how, "auto", "auto selection works despite swapped names")
end

return tests