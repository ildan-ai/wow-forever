local _ = ...

-- Tests for the stash request wiring in MehloGear/Scan.lua: the events
-- that change the character (login, gear, talents, level, item data
-- loading) ask Stash for a re-run, the quiet ones do not. Modeled on
-- tests/mehlogear_sheet_events_test.lua, but this file restores the
-- previous _G.CreateFrame after loading, so other test files loading
-- Scan.lua later are undisturbed.
local gearCalls = { events = {}, scripts = {} }
local previousCreateFrame = _G.CreateFrame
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
_G.CreateFrame = previousCreateFrame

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
-- a restore function that puts every touched global back. The optional
-- state.itemID makes every equipped slot answer with that item id, and
-- state.cached / state.requested drive the C_Item cache stubs, so the
-- pending-item path is reachable through the public wiring.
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
        GetInventoryItemID = function() return state.itemID end,
        GetInventoryItemLink = function() return nil end,
        C_Item = {
            IsItemDataCachedByID = function() return state.cached == true end,
            RequestLoadItemDataByID = function() state.cached = true end,
        },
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

-- Each test fires events with a Stash stub counting requests.

function tests.EnteringWorldRequestsOnce(_, assert_eq)
    local requests = 0
    local state = { now = 500, strength = 100,
        trait = traitApi({ 11, 0, 0 }, { "Arms", "Fury", "Protection" }) }
    withState(state, function()
        gearNs.Stash = { Request = function() requests = requests + 1 end }
        gearNs.db = { version = 1, characters = {} }
        -- C_Timer.After runs callbacks at once in the stubbed globals,
        -- so the delayed read runs inside the event.
        gearCalls.scripts.OnEvent(nil, "PLAYER_ENTERING_WORLD")
        assert_eq(gearNs.db.characters["guid-war"] ~= nil, true, "the record exists after entering world")
        assert_eq(requests, 1, "entering world requests once")
    end)
    gearNs.Stash = nil
end

function tests.EquipmentChangeRequests(_, assert_eq)
    local requests = 0
    local state = { now = 500, strength = 100,
        trait = traitApi({ 11, 0, 0 }, { "Arms", "Fury", "Protection" }) }
    withState(state, function()
        gearNs.Stash = { Request = function() requests = requests + 1 end }
        gearNs.db = { version = 1, characters = {} }
        gearCalls.scripts.OnEvent(nil, "PLAYER_ENTERING_WORLD")
        requests = 0
        gearCalls.scripts.OnEvent(nil, "PLAYER_EQUIPMENT_CHANGED", 5)
        assert_eq(requests, 1, "an equipment change requests once")
    end)
    gearNs.Stash = nil
end

function tests.TalentAndLevelRequest(_, assert_eq)
    local requests = 0
    local state = { now = 500, strength = 100,
        trait = traitApi({ 11, 0, 0 }, { "Arms", "Fury", "Protection" }) }
    withState(state, function()
        gearNs.Stash = { Request = function() requests = requests + 1 end }
        gearNs.db = { version = 1, characters = {} }
        gearCalls.scripts.OnEvent(nil, "PLAYER_ENTERING_WORLD")
        requests = 0

        gearCalls.scripts.OnEvent(nil, "TRAIT_CONFIG_UPDATED")
        assert_eq(requests, 1, "a trait config change requests once")

        gearCalls.scripts.OnEvent(nil, "PLAYER_TALENT_UPDATE")
        assert_eq(requests, 2, "a talent update requests again")

        -- The record exists after entering world (level 40), so 41
        -- raises the level and the branch runs.
        gearCalls.scripts.OnEvent(nil, "PLAYER_LEVEL_UP", 41)
        assert_eq(gearNs.db.characters["guid-war"].level, 41, "the level was raised to 41")
        assert_eq(requests, 3, "a level up requests again")
    end)
    gearNs.Stash = nil
end

function tests.QuietEventsDoNotRequest(_, assert_eq)
    local requests = 0
    local state = { now = 500, strength = 100,
        trait = traitApi({ 11, 0, 0 }, { "Arms", "Fury", "Protection" }) }
    withState(state, function()
        gearNs.Stash = { Request = function() requests = requests + 1 end }
        gearNs.db = { version = 1, characters = {} }
        gearCalls.scripts.OnEvent(nil, "PLAYER_ENTERING_WORLD")
        requests = 0

        gearCalls.scripts.OnEvent(nil, "ZONE_CHANGED_NEW_AREA")
        gearCalls.scripts.OnEvent(nil, "PLAYER_REGEN_ENABLED")
        gearCalls.scripts.OnEvent(nil, "ADDON_LOADED", "SomethingElse")
        gearCalls.scripts.OnEvent(nil, "ITEM_DATA_LOAD_RESULT", 4321)
        assert_eq(requests, 0, "quiet events never request")
    end)
    gearNs.Stash = nil
end

function tests.NoStashNoError(_, assert_eq)
    local state = { now = 500, strength = 100,
        trait = traitApi({ 11, 0, 0 }, { "Arms", "Fury", "Protection" }) }
    withState(state, function()
        gearNs.db = { version = 1, characters = {} }

        gearNs.Stash = nil
        gearCalls.scripts.OnEvent(nil, "PLAYER_ENTERING_WORLD")
        gearCalls.scripts.OnEvent(nil, "PLAYER_EQUIPMENT_CHANGED", 5)
        assert_eq(gearNs.db.characters["guid-war"] ~= nil, true, "the events still ran with no Stash")

        gearNs.Stash = {}
        gearCalls.scripts.OnEvent(nil, "PLAYER_ENTERING_WORLD")
        gearCalls.scripts.OnEvent(nil, "PLAYER_EQUIPMENT_CHANGED", 5)
        assert_eq(true, true, "a Stash without Request raises nothing")
    end)
    gearNs.Stash = nil
end

function tests.PendingItemDataRequests(_, assert_eq)
    local requests = 0
    -- A real item id on every slot, and a C_Item stub whose cache flag
    -- flips when the load is requested: that is how the client behaves,
    -- and it makes the pending path reachable through the public wiring
    -- (Scan.ReadSlot -> requestIfUncached -> pending[id] = true).
    local state = { now = 500, strength = 100, itemID = 12345,
        trait = traitApi({ 11, 0, 0 }, { "Arms", "Fury", "Protection" }) }
    withState(state, function()
        gearNs.Stash = { Request = function() requests = requests + 1 end }
        gearNs.db = { version = 1, characters = {} }

        -- Reading the slot marks the id pending and requests the load;
        -- the stub marks the data cached, as the client would once the
        -- ITEM_DATA_LOAD_RESULT arrives.
        gearCalls.scripts.OnEvent(nil, "PLAYER_EQUIPMENT_CHANGED", 5)
        requests = 0 -- an equipment change asks the stash too, so count from here

        gearCalls.scripts.OnEvent(nil, "ITEM_DATA_LOAD_RESULT", 12345)
        assert_eq(requests, 1, "a pending item load result requests once")

        -- The id is no longer pending, and the re-read found the data
        -- cached, so a second result for the same id adds nothing.
        gearCalls.scripts.OnEvent(nil, "ITEM_DATA_LOAD_RESULT", 12345)
        assert_eq(requests, 1, "a second result for the same id adds none")
    end)
    gearNs.Stash = nil
end

return tests
