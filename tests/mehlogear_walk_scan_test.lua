local _ = ...

-- Tests for the "walk in while the client is still loading" behaviour
-- (GR1..GR5) in MehloGear/Scan.lua. Modeled on
-- tests/mehlogear_sheet_scan_test.lua and
-- tests/mehlogear_sheet_events_test.lua. These tests are EXPECTED TO
-- FAIL on the current Scan.lua: they describe the guarded behaviour the
-- scanner must have, not the behaviour it has today.

-- The client's hidden ("secret") values report type "number" but raise
-- on any comparison. They are modeled with a LuaJIT ctype whose
-- comparison metamethods all raise. Only this file declares the type.
local ffi = require("ffi")
pcall(ffi.cdef, "typedef struct { int x; } mehlo_walk_secret_t;")
local function boom()
    error("hidden value compared")
end
local SECRET
pcall(function()
    local ctype = ffi.metatype("mehlo_walk_secret_t", {
        __eq = boom,
        __lt = boom,
        __le = boom,
        __add = boom,
        __sub = boom,
    })
    SECRET = ctype()
end)
assert(SECRET, "could not create the hidden-value ctype")

-- Scan.lua wires its own event frame at load time, so CreateFrame is
-- stubbed the same way the top of tests/mehlogear_sheet_events_test.lua
-- stubs it: the OnEvent handler is captured so the wiring tests can fire
-- events. _G.CreateFrame is restored after the files are loaded.
local gearCalls = { events = {}, scripts = {} }
local savedCreateFrame = _G.CreateFrame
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
for _, name in ipairs({ "Data.lua", "Weights.lua", "Judge.lua", "Sheet.lua" }) do
    local chunk = loadfile("MehloGear/" .. name)
    assert(chunk, "cannot load MehloGear/" .. name)
    chunk("MehloGear", gearNs)
end

-- Scan.lua must see the hidden values as numbers, so its chunk is loaded
-- into an environment whose `type` answers "number" for them. Every
-- other global falls through to _G, and global writes land in _G, so the
-- chunk behaves exactly as it does unpatched otherwise. setfenv runs
-- before the chunk.
local scanChunk = loadfile("MehloGear/Scan.lua")
assert(scanChunk, "cannot load MehloGear/Scan.lua")
local scanEnv = setmetatable({
    type = function(v)
        if rawequal(v, SECRET) then
            return "number"
        end
        return type(v)
    end,
}, { __index = _G, __newindex = _G })
setfenv(scanChunk, scanEnv)
scanChunk("MehloGear", gearNs)

_G.CreateFrame = savedCreateFrame

local Scan = gearNs.Scan
assert(type(Scan) == "table", "MehloGear did not define ns.Scan")
local onEvent = gearCalls.scripts.OnEvent
assert(type(onEvent) == "function", "Scan.lua did not set an OnEvent handler")

-- Builds an api-style table of client stat functions for Scan.ReadStats /
-- Scan.UpdateStats, copied from tests/mehlogear_sheet_scan_test.lua.
-- `overrides` replaces or (when the value is the string "absent") removes
-- the named field.
local function fakeStatsApi(overrides)
    local api = {
        UnitStat = function(unit, index)
            return index * 100, index * 100 + 20, 20, 0
        end,
        UnitArmor = function(unit)
            return 1200, 1500, 1400, 300
        end,
        UnitAttackPower = function(unit)
            return 200, 50, -10
        end,
        UnitRangedAttackPower = function(unit)
            return 100, 0, 0
        end,
        UnitDefenseSkill = function(unit)
            return 300, 15
        end,
        UnitResistance = function(unit, damageClass)
            return damageClass * 10, damageClass * 10 + 1, damageClass * 10 + 5, 4
        end,
        GetCritChance = function() return 5.5 end,
        GetRangedCritChance = function() return 6.5 end,
        GetSpellCritChance = function() return 7.5 end,
        GetDodgeChance = function() return 3.5 end,
        GetParryChance = function() return 4.5 end,
        GetBlockChance = function() return 0 end,
        GetSpellBonusDamage = function(school)
            local t = { [2] = 50, [3] = 40, [4] = 60, [5] = 45, [6] = 70, [7] = 55 }
            return t[school]
        end,
        GetSpellBonusHealing = function() return 90 end,
        GetManaRegen = function() return 2, 6 end,
        GetExpertise = function() return 3, 2, 1 end,
        GetCombatRatingBonus = function(index) return index * 0.5 end,
        GetHitModifier = function() return 1 end,
        GetRangedHitModifier = function() return 2 end,
        GetSpellHitModifier = function() return 3 end,
        CR_HIT_MELEE = 6,
        CR_HIT_RANGED = 7,
        CR_HIT_SPELL = 8,
        InCombatLockdown = function() return false end,
        GetAuraDataByIndex = function(unit, index, filter) return nil end,
        UnitGUID = function() return "guid-war" end,
        time = function() return 777 end,
        issecretvalue = function(v) return rawequal(v, SECRET) end,
    }
    for name, value in pairs(overrides or {}) do
        if value == "absent" then
            api[name] = nil
        else
            api[name] = value
        end
    end
    return api
end

-- Builds an api-style table of the gear calls Scan.ReadSlot /
-- Scan.ReadSlots / Scan.UpdateCharacter / Scan.UpdateSlot read.
local function fakeGearApi(state)
    state = state or {}
    local api = {
        UnitGUID = function() return "guid-war" end,
        UnitName = function() return "Brann", "Ironhide" end,
        UnitClass = function() return "Warrior", "WARRIOR" end,
        UnitLevel = function() return 40 end,
        time = function() return 777 end,
        INVSLOT_FIRST_EQUIPPED = 1,
        INVSLOT_LAST_EQUIPPED = 19,
        INVSLOT_AMMO = 0,
        C_Item = {},
    }
    api.GetInventoryItemID = function(_, slot)
        if slot == 1 then
            return 7000
        end
        if slot == 11 and state.slot11ID then
            return state.slot11ID
        end
        return nil
    end
    api.GetInventoryItemLink = function(_, slot)
        if slot == 1 then
            return state.link1 or "item:7000"
        end
        if slot == 11 and state.slot11ID then
            return state.slot11Link
        end
        return nil
    end
    return api
end

-- Installs the client globals the event wiring reads. Everything the
-- wiring touches is stubbed here; UnitStat is deliberately absent, the
-- stats read then returns "unsupported" without touching anything.
-- Returns a restore function that puts every touched global back.
local function installWiringGlobals(state)
    local globals = {
        UnitGUID = function() return "guid-war" end,
        UnitName = function() return "Brann", "Ironhide" end,
        UnitClass = function() return "Warrior", "WARRIOR" end,
        UnitLevel = function() return 40 end,
        time = function() return 777 end,
        InCombatLockdown = function() return false end,
        GetInventoryItemID = function(_, slot)
            if state.allEmpty then
                return nil
            end
            if slot == 1 then
                return 7000
            end
            if slot == 11 and state.answerSlot11 then
                return 7300
            end
            return nil
        end,
        GetInventoryItemLink = function(_, slot)
            if state.allEmpty then
                return nil
            end
            if slot == 1 then
                return "item:7000"
            end
            if slot == 11 and state.answerSlot11 then
                return "item:7300"
            end
            return nil
        end,
        C_Item = {},
        C_Timer = {
            After = function(_, delay, fn)
                state.history[#state.history + 1] = { delay = delay }
                state.queue[#state.queue + 1] = { delay = delay, fn = fn }
            end,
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

-- Builds the saved database the wiring reads through _G.MehloGearDB:
-- a record for guid-war with slot 1 filled (id 7000) and slot 11 filled
-- (id 7300). Returns the record.
local function savedRecord()
    local db = gearNs.Gear.EnsureDB({})
    local record = {
        guid = "guid-war",
        level = 1,
        lastSeen = 0,
        slots = {
            [1] = { itemID = 7000, link = "item:7000" },
            [11] = { itemID = 7300, link = "item:7300" },
        },
    }
    db.characters["guid-war"] = record
    return record
end

-- Runs the queued callbacks in order until the queue is empty. Callbacks
-- may queue more callbacks; the run count is capped at 20 so a broken
-- loop cannot hang the runner. Returns the number of callbacks run.
local function drainQueue(state)
    local runs = 0
    while #state.queue > 0 and runs < 20 do
        local entry = table.remove(state.queue, 1)
        runs = runs + 1
        entry.fn()
    end
    return runs
end

local tests = {}

-- GR1: a hidden value anywhere in the stat read must make the whole read
-- unavailable, never raise and never record half a read.

function tests.ReadStatsSurvivesHiddenAttributes(_, assert_eq)
    local ok, result = pcall(Scan.ReadStats, fakeStatsApi({
        UnitStat = function(unit, index)
            return SECRET, SECRET, 20, 0
        end,
    }))
    assert_eq(ok, true, "ReadStats must not raise on hidden attribute values")
    assert_eq(result.status, "unavailable", "hidden attributes make the read unavailable")
end

function tests.ReadStatsSurvivesHiddenCritChance(_, assert_eq)
    local ok, result = pcall(Scan.ReadStats, fakeStatsApi({
        GetCritChance = function() return SECRET end,
    }))
    assert_eq(ok, true, "ReadStats must not raise on a hidden crit chance")
    assert_eq(result.status, "unavailable", "one hidden rate makes the read unavailable")
end

function tests.UpdateStatsKeepsTheSnapshotWhenValuesAreHidden(_, assert_eq)
    local OLD = { capturedAt = 500, rows = { STRENGTH = { value = 100, base = 90 } } }
    local db = {
        version = 1,
        characters = {
            ["guid-war"] = { guid = "guid-war", level = 1, lastSeen = 0, slots = {}, stats = OLD },
        },
    }
    local ok, err = pcall(Scan.UpdateStats, db, fakeStatsApi({
        GetCritChance = function() return SECRET end,
    }))
    assert_eq(ok, true, "UpdateStats must not raise on a hidden value: " .. tostring(err))
    assert_eq(db.characters["guid-war"].stats, OLD,
        "the hidden read is unavailable, the old snapshot table is kept")
end

-- GR2: a hidden aura must count as a temporary buff (the scanner cannot
-- rule buffs out) without raising.

function tests.HasTemporaryBuffSurvivesHiddenExpiration(_, assert_eq)
    local ok, result = pcall(Scan.HasTemporaryBuff, fakeStatsApi({
        GetAuraDataByIndex = function(unit, index, filter)
            if index == 1 then
                return { expirationTime = SECRET }
            end
            return nil
        end,
    }))
    assert_eq(ok, true, "HasTemporaryBuff must not raise on a hidden expirationTime")
    assert_eq(result, true, "a hidden expirationTime counts as a temporary buff")
end

function tests.HasTemporaryBuffSurvivesAHiddenAura(_, assert_eq)
    local ok, result = pcall(Scan.HasTemporaryBuff, fakeStatsApi({
        GetAuraDataByIndex = function(unit, index, filter)
            if index == 1 then
                return SECRET
            end
            return nil
        end,
    }))
    assert_eq(ok, true, "HasTemporaryBuff must not raise on a hidden aura")
    assert_eq(result, true, "a hidden aura counts as a temporary buff")
end

-- GR5: the item level comes from the link the client answers. When the
-- link is unchanged, the saved item level is kept; when the link differs,
-- the item changed and the stale level must not survive.

function tests.UpdateCharacterKeepsTheItemLevelForTheSameLink(_, assert_eq)
    local db = { version = 1, characters = {} }
    db.characters["guid-war"] = {
        guid = "guid-war", level = 1, lastSeen = 0,
        slots = { [1] = { itemID = 7000, link = "item:7000", itemLevel = 55 } },
    }
    local ok, err = pcall(Scan.UpdateCharacter, db, fakeGearApi(), { slots = true })
    assert_eq(ok, true, "UpdateCharacter must not raise: " .. tostring(err))
    assert_eq(db.characters["guid-war"].slots[1].itemLevel, 55,
        "the same link keeps the saved item level")
end

function tests.UpdateCharacterDropsTheItemLevelForADifferentLink(_, assert_eq)
    local db = { version = 1, characters = {} }
    db.characters["guid-war"] = {
        guid = "guid-war", level = 1, lastSeen = 0,
        slots = { [1] = { itemID = 7000, link = "item:7000", itemLevel = 55 } },
    }
    local ok, err = pcall(Scan.UpdateCharacter, db, fakeGearApi({
        link1 = "item:7000:1",
    }), { slots = true })
    assert_eq(ok, true, "UpdateCharacter must not raise: " .. tostring(err))
    assert_eq(db.characters["guid-war"].slots[1].itemLevel, nil,
        "a different link means a different item, the stale level is dropped")
end

function tests.UpdateSlotKeepsTheItemLevelForTheSameLink(_, assert_eq)
    local db = { version = 1, characters = {} }
    db.characters["guid-war"] = {
        guid = "guid-war", level = 1, lastSeen = 0,
        slots = { [1] = { itemID = 7000, link = "item:7000", itemLevel = 55 } },
    }
    local ok, err = pcall(Scan.UpdateSlot, db, fakeGearApi(), 1)
    assert_eq(ok, true, "UpdateSlot must not raise: " .. tostring(err))
    assert_eq(db.characters["guid-war"].slots[1].itemLevel, 55,
        "a single-slot reread with the same link keeps the saved item level")
end

-- GR4: the walk-in wiring. A slot that read filled before and reads empty
-- right after login may just be an unloaded client, so it is only cleared
-- after a later confirming read still finds it empty.

local function runWiringTest(assert_eq, midCallback, expectCleared)
    local state = { queue = {}, history = {}, answerSlot11 = false }
    local savedMehloGearDB = _G.MehloGearDB
    local restore = installWiringGlobals(state)
    local ok, err = pcall(function()
        gearNs.db = nil
        local record = savedRecord()
        _G.MehloGearDB = gearNs.Gear.EnsureDB({})
        _G.MehloGearDB.characters["guid-war"] = record

        onEvent(nil, "PLAYER_ENTERING_WORLD")

        -- The first queued callback is the normal delayed full read.
        assert_eq(#state.queue >= 1, true, "a read was queued")
        local first = table.remove(state.queue, 1)
        first.fn()
        -- One read is not enough to clear a slot: the client may simply
        -- not have loaded it yet.
        assert_eq(record.slots[11] ~= nil, true,
            "after the first read the empty slot is still kept")

        if midCallback then
            midCallback(state)
        end

        -- Every further queued callback runs, including any the earlier
        -- ones queue (the confirming reread), capped at 20 runs.
        local runs = drainQueue(state)
        assert_eq(runs < 20, true, "the queue drained without hitting the cap")

        -- The confirming read must have been queued with a real delay.
        local confirmed = false
        for _, entry in ipairs(state.history) do
            if entry.delay >= 3 then
                confirmed = true
            end
        end
        assert_eq(confirmed, true,
            "a confirming read was queued with a delay of at least 3 seconds")

        if expectCleared then
            assert_eq(record.slots[11], nil,
                "the confirmed empty slot is cleared")
        else
            assert_eq(record.slots[11] ~= nil, true,
                "the answered slot is kept")
        end
        assert_eq(record.slots[1] ~= nil and record.slots[1].itemID, 7000,
            "slot 1 keeps its item")
    end)
    gearNs.db = nil
    _G.MehloGearDB = savedMehloGearDB
    restore()
    assert(ok, err)
end

function tests.EnterWorldClearsAnEmptySlotOnlyAfterAConfirmingRead(_, assert_eq)
    -- Slot 11 stays empty the whole time: after a later confirming read
    -- it must be gone, while slot 1 keeps its item.
    runWiringTest(assert_eq, nil, true)
end

function tests.EnterWorldKeepsASlotThatAnswersAgain(_, assert_eq)
    -- Guard A: slot 11 reads filled again (id 7300, link "item:7300")
    -- before the later callbacks run, so it is kept with its answer.
    runWiringTest(assert_eq, function(state)
        state.answerSlot11 = true
    end, false)
end

function tests.EnterWorldKeepsEverythingWhileTheClientStillLoads(_, assert_eq)
    -- Guard B: from the confirming read on, every slot reads empty (the
    -- client is still loading), so nothing at all is cleared.
    runWiringTest(assert_eq, function(state)
        state.allEmpty = true
    end, false)
end

return tests
