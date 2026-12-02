local _ = ...

local gearCalls = { events = {}, scripts = {} }
_G.CreateFrame = function()
    return {
        RegisterEvent = function(_, event)
            gearCalls.events[#gearCalls.events + 1] = event
        end,
        SetScript = function(_, script, handler)
            gearCalls.scripts[script] = handler
        end,
    }
end

local gearNs = {}
local FILES = { "Data.lua", "Weights.lua", "Judge.lua", "Scan.lua" }
for index = 1, #FILES do
    local chunk = loadfile("MehloGear/" .. FILES[index])
    assert(chunk, "cannot load MehloGear/" .. FILES[index])
    chunk("MehloGear", gearNs)
end

local F = loadfile("tests/mehlogear_fixture.lua")()
F.load()

local GLOBAL_NAMES = { "UnitGUID", "UnitName", "UnitClass", "UnitLevel", "time",
    "GetInventoryItemID", "GetInventoryItemLink", "C_Item", "C_Timer",
    "C_SpecializationInfo", "C_Traits" }

local function withGlobals(globals, fn)
    local saved = {}
    for _, name in ipairs(GLOBAL_NAMES) do
        saved[name] = _G[name]
    end
    for name, value in pairs(globals) do
        _G[name] = value
    end
    local ok, err = pcall(fn)
    for _, name in ipairs(GLOBAL_NAMES) do
        _G[name] = saved[name]
    end
    assert(ok, err)
end

local function fakeTraitGlobals(groups, fail)
    local api = {}
    api.GetActiveSpecGroup = function() return 1 end
    api.GetCombatConfigIDForSpecGroup = function(g) return 900 + g end
    api.GetConfigInfo = function(configID)
        if fail then
            error("boom")
        end
        return { treeIDs = { 77 } }
    end
    api.GetGroupDisplayInfoByTreeID = function(treeID)
        return {
            { groupID = 101 },
            { groupID = 102 },
            { groupID = 103 },
        }
    end
    api.GetGroupCurrencyInfo = function(configID, groupIDs)
        local result = {}
        for i = 1, #groupIDs do
            local gid = groupIDs[i]
            local pos = gid - 100
            if (groups[pos] or 0) > 0 then
                result[#result + 1] = { traitNodeGroupID = gid, currencyInfos = { { spent = groups[pos] } } }
            end
        end
        return result
    end
    return {
        C_SpecializationInfo = {
            GetActiveSpecGroup = api.GetActiveSpecGroup,
            GetCombatConfigIDForSpecGroup = api.GetCombatConfigIDForSpecGroup,
        },
        C_Traits = {
            GetConfigInfo = api.GetConfigInfo,
            GetGroupDisplayInfoByTreeID = api.GetGroupDisplayInfoByTreeID,
            GetGroupCurrencyInfo = api.GetGroupCurrencyInfo,
        },
    }
end

local function fire(globals, db, event, ...)
    local args = { n = select("#", ...), ... }
    withGlobals(globals, function()
        gearNs.db = db
        gearCalls.scripts.OnEvent(nil, event, unpack(args, 1, args.n))
    end)
end

local function hunterRecord(level, extra)
    extra = extra or {}
    local record = F.record("HUNTER", level,
        { [6] = F.slot(9100, "[Worn]", "INVTYPE_WAIST") }, extra)
    record.guid = "guid-hunter"
    return record
end

local tests = {}

function tests.LevelUpEventIsRegistered(ns, assert_eq)
    local found = false
    for _, event in ipairs(gearCalls.events) do
        if event == "PLAYER_LEVEL_UP" then
            found = true
            break
        end
    end
    assert_eq(found, true, "PLAYER_LEVEL_UP is registered")
end

-- client order unverified on Forever; in-game check owed
function tests.LevelUpPayloadBeatsAStaleUnitLevel(ns, assert_eq)
    local record = hunterRecord(20)
    local db = { version = 1, characters = { ["guid-hunter"] = record } }
    fire({
        UnitGUID = function() return "guid-hunter" end,
        UnitLevel = function() return 20 end,
        time = function() return 500 end,
    }, db, "PLAYER_LEVEL_UP", 21)
    assert_eq(record.level, 21, "payload 21 raises level from 20")
end

function tests.LevelUpFallsBackToUnitLevelWithoutPayload(ns, assert_eq)
    local record = hunterRecord(20)
    local db = { version = 1, characters = { ["guid-hunter"] = record } }
    fire({
        UnitGUID = function() return "guid-hunter" end,
        UnitLevel = function() return 21 end,
        time = function() return 500 end,
    }, db, "PLAYER_LEVEL_UP")
    assert_eq(record.level, 21, "UnitLevel 21 raises level from 20")
end

function tests.LevelUpNeverLowersTheSavedLevel(ns, assert_eq)
    local record = hunterRecord(20)
    local db = { version = 1, characters = { ["guid-hunter"] = record } }
    fire({
        UnitGUID = function() return "guid-hunter" end,
        UnitLevel = function() return 20 end,
        time = function() return 500 end,
    }, db, "PLAYER_LEVEL_UP", 19)
    assert_eq(record.level, 20, "payload 19 does not lower level")

    local record2 = hunterRecord(20)
    local db2 = { version = 1, characters = { ["guid-hunter"] = record2 } }
    fire({
        UnitGUID = function() return "guid-hunter" end,
        UnitLevel = function() return 18 end,
        time = function() return 500 end,
    }, db2, "PLAYER_LEVEL_UP", 19)
    assert_eq(record2.level, 20, "payload 19 and UnitLevel 18 does not lower level")
end

function tests.LevelUpKeepsTheTreeAfterAValidRead(ns, assert_eq)
    local S = {
        AGI = "ITEM_MOD_AGILITY_SHORT",
        STA = "ITEM_MOD_STAMINA_SHORT",
        ARMOR = "RESISTANCE0_NAME",
    }

    local items = {
        ["[Worn]"] = { stats = { [S.ARMOR] = 48, [S.AGI] = 4, [S.STA] = 4 } },
        ["[Cand]"] = { stats = { [S.ARMOR] = 51, [S.AGI] = 5, [S.STA] = 5 } },
    }

    local record = hunterRecord(20, { spec = 1, specPoints = 17, specLevel = 20 })
    local db = { version = 1, characters = { ["guid-hunter"] = record } }

    local candItem = {
        itemID = 9002, link = "[Cand]", itemLevel = 20,
        minLevel = 1, equipLoc = "INVTYPE_WAIST", classID = 4, subclassID = 2,
    }

    local traitGlobals = fakeTraitGlobals({ 31, 0, 0 })
    local globals = {
        UnitGUID = function() return "guid-hunter" end,
        UnitLevel = function() return 20 end,
        time = function() return 500 end,
    }
    for name, value in pairs(traitGlobals) do
        globals[name] = value
    end

    fire(globals, db, "PLAYER_LEVEL_UP", 21)

    assert_eq(record.level, 21, "level raised to 21")
    assert_eq(record.specLevel, 21, "specLevel raised to 21")
    assert_eq(record.spec, 1, "spec unchanged")

    F.withVerified(gearNs.Gear, "HUNTER", function()
        local capturedSpec
        local originalRow = gearNs.Gear.Weights.Row
        gearNs.Gear.Weights.Row = function(class, spec, level)
            capturedSpec = spec
            return originalRow(class, spec, level)
        end
        local v = gearNs.Gear.Judge(F.api(items), record, candItem)
        gearNs.Gear.Weights.Row = originalRow
        assert_eq(capturedSpec, 1, "judge uses spec 1, not the default row")
    end)
end

function tests.LevelUpFailedReadKeepsOldSpecAndUsesTheDefaultRow(ns, assert_eq)
    local S = {
        AGI = "ITEM_MOD_AGILITY_SHORT",
        STA = "ITEM_MOD_STAMINA_SHORT",
        ARMOR = "RESISTANCE0_NAME",
    }

    local items = {
        ["[Worn]"] = { stats = { [S.ARMOR] = 48, [S.AGI] = 4, [S.STA] = 4 } },
        ["[Cand]"] = { stats = { [S.ARMOR] = 51, [S.AGI] = 5, [S.STA] = 5 } },
    }

    local record = hunterRecord(20, { spec = 1, specPoints = 17, specLevel = 20 })
    local db = { version = 1, characters = { ["guid-hunter"] = record } }

    local candItem = {
        itemID = 9002, link = "[Cand]", itemLevel = 20,
        minLevel = 1, equipLoc = "INVTYPE_WAIST", classID = 4, subclassID = 2,
    }

    local traitGlobals = fakeTraitGlobals({ 31, 0, 0 }, true)
    local globals = {
        UnitGUID = function() return "guid-hunter" end,
        UnitLevel = function() return 20 end,
        time = function() return 500 end,
    }
    for name, value in pairs(traitGlobals) do
        globals[name] = value
    end

    fire(globals, db, "PLAYER_LEVEL_UP", 21)

    assert_eq(record.level, 21, "level raised to 21")
    assert_eq(record.spec, 1, "spec unchanged after failed read")
    assert_eq(record.specPoints, 17, "specPoints unchanged after failed read")
    assert_eq(record.specLevel, 20, "specLevel unchanged after failed read")

    F.withVerified(gearNs.Gear, "HUNTER", function()
        local capturedSpec
        local originalRow = gearNs.Gear.Weights.Row
        gearNs.Gear.Weights.Row = function(class, spec, level)
            capturedSpec = spec
            return originalRow(class, spec, level)
        end
        local v = gearNs.Gear.Judge(F.api(items), record, candItem)
        gearNs.Gear.Weights.Row = originalRow
        assert_eq(capturedSpec, nil, "judge uses the default row (spec is nil)")
    end)
end

function tests.LevelUpWithNoRecordWritesNothing(ns, assert_eq)
    local db = { version = 1, characters = {} }
    local ok, err = pcall(function()
        withGlobals({
            UnitGUID = function() return nil end,
            time = function() return 500 end,
        }, function()
            gearNs.db = db
            gearCalls.scripts.OnEvent(nil, "PLAYER_LEVEL_UP", 21)
        end)
    end)
    assert_eq(ok, true, "no error when db.characters is empty and guid is nil")
    -- No record created
    assert_eq(next(db.characters), nil, "db.characters still empty")

    local db2 = { version = 1, characters = {} }
    local globals = {
        UnitGUID = function() return "guid-hunter" end,
        UnitLevel = function() return 20 end,
        time = function() return 500 end,
    }
    local ok2, err2 = pcall(function()
        withGlobals(globals, function()
            gearNs.db = db2
            gearCalls.scripts.OnEvent(nil, "PLAYER_LEVEL_UP", 21)
        end)
    end)
    assert_eq(ok2, true, "no error when db.characters is empty and guid is set")
    assert_eq(next(db2.characters), nil, "db2.characters still empty")
end

function tests.LevelUpLetsTheJudgeSeeTheNewLevel(ns, assert_eq)
    local S = {
        AGI = "ITEM_MOD_AGILITY_SHORT",
        STA = "ITEM_MOD_STAMINA_SHORT",
        ARMOR = "RESISTANCE0_NAME",
    }

    local items = {
        ["[Worn]"] = { stats = { [S.ARMOR] = 48, [S.AGI] = 4, [S.STA] = 4 } },
        ["[Cand]"] = { stats = { [S.ARMOR] = 51, [S.AGI] = 5, [S.STA] = 5 } },
    }

    local record = hunterRecord(20, { spec = 1, specPoints = 17, specLevel = 20 })
    local db = { version = 1, characters = { ["guid-hunter"] = record } }

    local candItem = {
        itemID = 9002, link = "[Cand]", itemLevel = 20,
        minLevel = 21, equipLoc = "INVTYPE_WAIST", classID = 4, subclassID = 2,
    }

    -- Judge before the event: gated by minimum level, returns nil
    F.withVerified(gearNs.Gear, "HUNTER", function()
        local v = gearNs.Gear.Judge(F.api(items), record, candItem)
        assert_eq(v, nil, "before level-up, item minLevel 21 gates level 20")
    end)

    -- Fire PLAYER_LEVEL_UP with payload 21
    fire({
        UnitGUID = function() return "guid-hunter" end,
        UnitLevel = function() return 20 end,
        time = function() return 500 end,
    }, db, "PLAYER_LEVEL_UP", 21)

    -- Judge the same record table after the event
    F.withVerified(gearNs.Gear, "HUNTER", function()
        local v = gearNs.Gear.Judge(F.api(items), record, candItem)
        assert_eq(type(v), "table", "after level-up, judge returns a table")
    end)
end

return tests