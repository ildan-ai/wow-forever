local _ = ...

-- Tests for talent names and stat capture wiring in MehloGear/Scan.lua.
-- Modeled on tests/mehlogear_test.lua: CreateFrame is stubbed the same
-- way, and what the frame registers is captured for the tests below.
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
local FILES = { "Data.lua", "Weights.lua", "Judge.lua", "Sheet.lua", "Scan.lua" }
for index = 1, #FILES do
    local chunk = loadfile("MehloGear/" .. FILES[index])
    assert(chunk, "cannot load MehloGear/" .. FILES[index])
    chunk("MehloGear", gearNs)
end
local Scan = gearNs.Scan
assert(type(Scan) == "table", "Scan.lua did not define ns.Scan")

-- Builds a trait api table for Scan.ReadSpec / Scan.UpdateSpec and the
-- event wiring. `groups` is an array of three numbers (points spent per
-- tree in display order); `names` is an array of three talent names,
-- entries may be nil. Group ids are 101, 102, 103 and pos = gid - 100.
local function traitApi(groups, names)
    local api = {}

    api.GetActiveSpecGroup = function() return 1 end
    api.GetCombatConfigIDForSpecGroup = function(g) return 900 + g end

    api.GetConfigInfo = function()
        return { treeIDs = { 77 } }
    end

    api.GetGroupDisplayInfoByTreeID = function()
        local displays = {}
        for i = 1, 3 do
            local entry = { groupID = 100 + i }
            if names[i] ~= nil then
                entry.displayName = names[i]
            end
            displays[i] = entry
        end
        return displays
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

    return api
end

-- Installs the client globals the wiring reads, from the table `state`
-- read at call time so a test can change state between events. Returns
-- a restore function that puts every touched global back.
local function installGlobals(state)
    local globals = {
        UnitGUID = function() return "guid-war" end,
        UnitName = function() return "Brann", "Ironhide" end,
        UnitClass = function() return "Warrior", "WARRIOR" end,
        UnitLevel = function() return 40 end,
        time = function() return state.now end,
        C_Timer = { After = function(_, callback) callback() end },
        InCombatLockdown = function() return state.combat == true end,
        UnitStat = function(_, index) return 100, state.strength + index, 0, 0 end,
        UnitArmor = function() return 1000, 1000, 1000, 0 end,
        UnitAttackPower = function() return 100, 0, 0 end,
        UnitRangedAttackPower = function() return 50, 0, 0 end,
        UnitDefenseSkill = function() return 200, 0 end,
        UnitResistance = function() return 0, 0, 0, 0 end,
        GetCritChance = function() return 1 end,
        GetRangedCritChance = function() return 1 end,
        GetSpellCritChance = function() return 1 end,
        GetDodgeChance = function() return 1 end,
        GetParryChance = function() return 1 end,
        GetBlockChance = function() return 1 end,
        GetSpellBonusDamage = function() return 0 end,
        GetSpellBonusHealing = function() return 0 end,
        GetManaRegen = function() return 0, 0 end,
        GetExpertise = function() return 0, 0, 0 end,
        GetCombatRatingBonus = function() return 0 end,
        GetHitModifier = function() return 0 end,
        GetRangedHitModifier = function() return 0 end,
        GetSpellHitModifier = function() return 0 end,
        CR_HIT_MELEE = 6,
        CR_HIT_RANGED = 7,
        CR_HIT_SPELL = 8,
        C_UnitAuras = { GetAuraDataByIndex = function() return nil end },
        GetInventoryItemID = function() return nil end,
        GetInventoryItemLink = function() return nil end,
        C_Item = {},
        C_SpecializationInfo = {
            GetActiveSpecGroup = state.trait.GetActiveSpecGroup,
            GetCombatConfigIDForSpecGroup = state.trait.GetCombatConfigIDForSpecGroup,
        },
        C_Traits = {
            GetConfigInfo = state.trait.GetConfigInfo,
            GetGroupDisplayInfoByTreeID = state.trait.GetGroupDisplayInfoByTreeID,
            GetGroupCurrencyInfo = state.trait.GetGroupCurrencyInfo,
        },
    }
    local saved = {}
    for name, value in pairs(globals) do
        saved[name] = _G[name]
        _G[name] = value
    end
    return function()
        for name, value in pairs(saved) do
            _G[name] = value
        end
    end
end

-- Runs fn with the globals installed; restore runs even on failure.
local function withState(state, fn)
    local restore = installGlobals(state)
    local ok, err = pcall(fn)
    restore()
    assert(ok, err)
end

local tests = {}

function tests.ReadSpecReturnsTalentNamesInDisplayOrder(_, assert_eq)
    local result = Scan.ReadSpec(traitApi({ 11, 0, 0 }, { "Arms", "Fury", "Protection" }))
    assert_eq(result.status, "ok", "status is ok")
    assert_eq(result.tree, 1, "tree is 1")
    assert_eq(result.talents ~= nil, true, "talents is a list")
    assert_eq(#result.talents, 3, "three talents")
    assert_eq(result.talents[1].name, "Arms", "first name")
    assert_eq(result.talents[1].points, 11, "first points")
    assert_eq(result.talents[2].name, "Fury", "second name")
    assert_eq(result.talents[2].points, 0, "second points")
    assert_eq(result.talents[3].name, "Protection", "third name")
    assert_eq(result.talents[3].points, 0, "third points")
end

function tests.ReadSpecTalentsNilWhenANameIsMissing(_, assert_eq)
    local result = Scan.ReadSpec(traitApi({ 11, 0, 0 }, { "Arms", nil, "Protection" }))
    assert_eq(result.status, "ok", "status is ok")
    assert_eq(result.tree, 1, "tree is 1")
    assert_eq(result.talents, nil, "talents nil when a name is missing")
end

function tests.UpdateSpecStoresTheTalents(_, assert_eq)
    local db = { version = 1, characters = {} }
    local api = traitApi({ 0, 21, 5 }, { "Arms", "Fury", "Protection" })
    api.UnitGUID = function() return "guid-war" end
    api.time = function() return 5 end
    api.UnitLevel = function() return 40 end
    Scan.UpdateSpec(db, api)
    local record = db.characters["guid-war"]
    assert_eq(record.spec, 2, "spec is 2")
    assert_eq(record.talents[2].name, "Fury", "talent 2 name")
    assert_eq(record.talents[2].points, 21, "talent 2 points")
end

function tests.UpdateSpecClearsTalentsOnFailureWhenAsked(_, assert_eq)
    local db = { version = 1, characters = {} }
    local api = traitApi({ 0, 21, 5 }, { "Arms", "Fury", "Protection" })
    api.UnitGUID = function() return "guid-war" end
    api.time = function() return 5 end
    api.UnitLevel = function() return 40 end
    Scan.UpdateSpec(db, api)
    local record = db.characters["guid-war"]

    -- A failed read with clearOnFailure = true clears spec and talents.
    Scan.UpdateSpec(db, { UnitGUID = function() return "guid-war" end }, true)
    assert_eq(record.talents, nil, "talents cleared on failure")
    assert_eq(record.spec, nil, "spec cleared on failure")

    -- Without clearOnFailure a record that has talents keeps them.
    local db2 = { version = 1, characters = {} }
    Scan.UpdateSpec(db2, api)
    local record2 = db2.characters["guid-war"]
    Scan.UpdateSpec(db2, { UnitGUID = function() return "guid-war" end })
    assert_eq(record2.talents[2].name, "Fury", "talents kept without clearOnFailure")
    assert_eq(record2.talents[2].points, 21, "points kept without clearOnFailure")
end

function tests.EventsRegisterRegenAndNeverAuras(_, assert_eq)
    local seen = {}
    for _, event in ipairs(gearCalls.events) do
        seen[event] = true
    end
    assert_eq(seen.PLAYER_REGEN_ENABLED, true, "PLAYER_REGEN_ENABLED is registered")
    assert_eq(seen.UNIT_AURA, nil, "UNIT_AURA is not registered")
    assert_eq(seen.UNIT_STATS, nil, "UNIT_STATS is not registered")
    assert_eq(seen.UNIT_ATTACK_POWER, nil, "UNIT_ATTACK_POWER is not registered")
end

function tests.EnteringWorldCapturesTalentsAndStats(_, assert_eq)
    local state = { now = 500, strength = 100,
        trait = traitApi({ 11, 0, 0 }, { "Arms", "Fury", "Protection" }) }
    withState(state, function()
        gearNs.db = { version = 1, characters = {} }
        gearCalls.scripts.OnEvent(nil, "PLAYER_ENTERING_WORLD")
        local record = gearNs.db.characters["guid-war"]
        assert_eq(record.talents[1].name, "Arms", "talent 1 name recorded")
        assert_eq(record.stats.capturedAt, 500, "stats capturedAt is 500")
        assert_eq(record.stats.rows.STRENGTH.value, 101, "STRENGTH value is 101")
    end)
end

function tests.EquipmentChangeRecapturesStats(_, assert_eq)
    local state = { now = 500, strength = 100,
        trait = traitApi({ 11, 0, 0 }, { "Arms", "Fury", "Protection" }) }
    withState(state, function()
        gearNs.db = { version = 1, characters = {} }
        gearCalls.scripts.OnEvent(nil, "PLAYER_ENTERING_WORLD")
        state.strength = 200
        state.now = 600
        gearCalls.scripts.OnEvent(nil, "PLAYER_EQUIPMENT_CHANGED", 5)
        local record = gearNs.db.characters["guid-war"]
        assert_eq(record.stats.capturedAt, 600, "stats capturedAt is 600")
        assert_eq(record.stats.rows.STRENGTH.value, 201, "STRENGTH value is 201")
    end)
end

function tests.LevelUpAndTalentChangeRecaptureStats(_, assert_eq)
    local state = { now = 500, strength = 100,
        trait = traitApi({ 11, 0, 0 }, { "Arms", "Fury", "Protection" }) }
    withState(state, function()
        gearNs.db = { version = 1, characters = {} }
        gearCalls.scripts.OnEvent(nil, "PLAYER_ENTERING_WORLD")
        local record = gearNs.db.characters["guid-war"]

        state.now = 700
        state.strength = 300
        gearCalls.scripts.OnEvent(nil, "PLAYER_LEVEL_UP", 41)
        assert_eq(record.stats.capturedAt, 700, "level up recaptured at 700")

        state.now = 800
        state.strength = 400
        gearCalls.scripts.OnEvent(nil, "TRAIT_CONFIG_UPDATED")
        assert_eq(record.stats.capturedAt, 800, "trait change recaptured at 800")
        assert_eq(record.stats.rows.STRENGTH.value, 401, "STRENGTH value is 401")

        state.now = 900
        gearCalls.scripts.OnEvent(nil, "PLAYER_TALENT_UPDATE")
        assert_eq(record.stats.capturedAt, 900, "talent update recaptured at 900")
    end)
end

function tests.AuraEventsNeverCapture(_, assert_eq)
    local state = { now = 500, strength = 100,
        trait = traitApi({ 11, 0, 0 }, { "Arms", "Fury", "Protection" }) }
    withState(state, function()
        gearNs.db = { version = 1, characters = {} }
        gearCalls.scripts.OnEvent(nil, "PLAYER_ENTERING_WORLD")
        local record = gearNs.db.characters["guid-war"]

        state.now = 1000
        state.strength = 999
        gearCalls.scripts.OnEvent(nil, "UNIT_AURA", "player")
        gearCalls.scripts.OnEvent(nil, "UNIT_STATS")
        gearCalls.scripts.OnEvent(nil, "UNIT_ATTACK_POWER")
        assert_eq(record.stats.capturedAt, 500, "stats capturedAt still 500")
        assert_eq(record.stats.rows.STRENGTH.value, 101, "STRENGTH value still 101")
    end)
end

function tests.CombatDefersTheCaptureUntilRegen(_, assert_eq)
    local state = { now = 500, strength = 100, combat = true,
        trait = traitApi({ 11, 0, 0 }, { "Arms", "Fury", "Protection" }) }
    withState(state, function()
        gearNs.db = { version = 1, characters = {} }
        gearCalls.scripts.OnEvent(nil, "PLAYER_ENTERING_WORLD")
        local record = gearNs.db.characters["guid-war"]
        assert_eq(record ~= nil, true, "the record exists")
        assert_eq(record.stats, nil, "stats are nil while in combat")

        state.combat = false
        state.now = 550
        gearCalls.scripts.OnEvent(nil, "PLAYER_REGEN_ENABLED")
        assert_eq(record.stats.capturedAt, 550, "regen captured at 550")

        state.now = 560
        gearCalls.scripts.OnEvent(nil, "PLAYER_REGEN_ENABLED")
        assert_eq(record.stats.capturedAt, 550, "nothing pending, capturedAt stays 550")
    end)
end

function tests.LiveStatsReadsTheClientNow(_, assert_eq)
    local state = { now = 1234, strength = 10,
        trait = traitApi({ 11, 0, 0 }, { "Arms", "Fury", "Protection" }) }
    withState(state, function()
        local live = Scan.LiveStats()
        assert_eq(live.capturedAt, 1234, "live capturedAt is 1234")
        assert_eq(live.rows.STRENGTH.value, 11, "live STRENGTH value is 11")

        state.combat = true
        assert_eq(Scan.LiveStats(), nil, "live stats are nil in combat")
    end)
end

return tests
