local ns = ...

-- Scan.lua wires its own event frame at load time, so CreateFrame is
-- stubbed the way mehloskills_test.lua stubs it, and the captured
-- OnEvent handler drives the trainer events here.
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

local ns2 = {}
local dataChunk = loadfile("MehloSkills/Data.lua")
assert(dataChunk, "cannot load MehloSkills/Data.lua")
dataChunk("MehloSkills", ns2)
assert(type(ns2.Skills) == "table", "Data.lua did not define ns.Skills")

local scanChunk = loadfile("MehloSkills/Scan.lua")
assert(scanChunk, "cannot load MehloSkills/Scan.lua")
scanChunk("MehloSkills", ns2)
local Scan = ns2.Scan
assert(type(Scan) == "table", "Scan.lua did not define ns.Scan")

-- The Beast Training window: Growl and Natural Armor, with the rank
-- lines the client hands over right now. The rank text starts empty
-- and fills in later, as it does in game.
local PET_SERVICES = {
    { name = "Growl", subText = "", category = "available", level = 10, cost = 0, icon = 132150 },
    { name = "Natural Armor", subText = "", category = "available", level = 1, cost = 0, icon = 132158 },
}

local readCount = 0

-- Stub just the client globals the wiring reads, run fn, then put the
-- globals back so other tests see a clean world. C_Timer.After
-- captures its callback instead of running it.
local function withClient(fn)
    local names = { "C_Trainer", "C_Timer", "Enum", "MehloSkillsDB",
        "UnitGUID", "UnitName", "UnitLevel", "UnitExists",
        "UnitCreatureFamily", "GetNumTrainerServices",
        "GetTrainerServiceInfo", "GetTrainerServiceCost", "time" }
    local saved = {}
    for _, name in ipairs(names) do
        saved[name] = _G[name]
    end
    _G.C_Trainer = { GetTrainerType = function() return 3 end }
    _G.GetNumTrainerServices = function()
        readCount = readCount + 1
        return #PET_SERVICES
    end
    _G.GetTrainerServiceInfo = function(index)
        local service = PET_SERVICES[index]
        if service then
            return service.name, service.category, service.icon, service.level,
                service.subText, "Training"
        end
    end
    _G.GetTrainerServiceCost = function(index)
        local service = PET_SERVICES[index]
        return service and service.cost or nil
    end
    _G.UnitGUID = function() return "guid-hunter" end
    _G.UnitName = function(unit)
        if unit == "pet" then return "Hiss" end
        return "Mehl", "Oa"
    end
    _G.UnitLevel = function(unit)
        if unit == "pet" then return 12 end
        return 20
    end
    _G.UnitExists = function(unit) return unit == "pet" end
    _G.UnitCreatureFamily = function(unit)
        if unit == "pet" then return "Cat" end
        return nil
    end
    _G.time = function() return 1000 end
    local timers = {}
    _G.C_Timer = { After = function(_, callback)
        timers[#timers + 1] = callback
    end }
    local ok, err = pcall(fn, timers)
    for _, name in ipairs(names) do
        _G[name] = saved[name]
    end
    assert(ok, err)
end

local tests = {}

local function registered()
    local seen = {}
    for _, event in ipairs(frameCalls.events) do
        seen[event] = true
    end
    return seen
end

function tests.TrainerEventsRegistered(_, assert_eq)
    local seen = registered()
    assert_eq(seen.SPELL_TEXT_UPDATE, true, "spell text updates registered")
    assert_eq(seen.TRAINER_CLOSED, true, "trainer close registered")
    assert_eq(seen.TRAINER_SHOW, true, "trainer show still registered")
end

-- The rank line arrives after the window opened; SPELL_TEXT_UPDATE
-- rereads the list and the saved Growl row gains its rank.
function tests.SpellTextUpdateFillsLateRank(_, assert_eq)
    withClient(function()
        ns2.db = nil
        readCount = 0
        PET_SERVICES[1].subText = ""
        local handler = frameCalls.scripts.OnEvent
        handler(nil, "TRAINER_SHOW")
        local record = ns2.db.characters["guid-hunter"]
        assert_eq(record.petTrainer.services[1].name, "Growl", "the row was saved")
        assert_eq(record.petTrainer.services[1].subText, nil,
            "an empty rank line is saved as missing")
        PET_SERVICES[1].subText = "Rank 1"
        handler(nil, "SPELL_TEXT_UPDATE")
        assert_eq(record.petTrainer.services[1].subText, "Rank 1",
            "the late rank line lands in the saved row")
    end)
end

-- The same fill without SPELL_TEXT_UPDATE: the timer scheduled on
-- TRAINER_SHOW rereads the list one second later.
function tests.TimerRereadFillsLateRank(_, assert_eq)
    withClient(function(timers)
        ns2.db = nil
        readCount = 0
        PET_SERVICES[1].subText = ""
        local handler = frameCalls.scripts.OnEvent
        handler(nil, "TRAINER_SHOW")
        local record = ns2.db.characters["guid-hunter"]
        assert_eq(record.petTrainer.services[1].subText, nil,
            "the first read saved the row without a rank")
        assert_eq(#timers > 0, true, "TRAINER_SHOW scheduled a reread")
        PET_SERVICES[1].subText = "Rank 1"
        for _, callback in ipairs(timers) do
            callback()
        end
        assert_eq(record.petTrainer.services[1].subText, "Rank 1",
            "the delayed reread saved the rank line")
    end)
end

-- A pet called out is read again once its name and rank text have loaded.
function tests.APetCalledOutIsReadAgain(_, assert_eq)
    withClient(function(timers)
        frameCalls.scripts.OnEvent(nil, "UNIT_PET", "player")
        assert_eq(#timers, 1, "a later read is scheduled")
    end)
end

-- Once the window closed, SPELL_TEXT_UPDATE reads nothing.
function tests.ClosedTrainerIgnoresSpellTextUpdate(_, assert_eq)
    withClient(function()
        ns2.db = nil
        readCount = 0
        local handler = frameCalls.scripts.OnEvent
        handler(nil, "TRAINER_SHOW")
        local readsAfterShow = readCount
        handler(nil, "TRAINER_CLOSED")
        handler(nil, "SPELL_TEXT_UPDATE")
        handler(nil, "SPELL_TEXT_UPDATE")
        assert_eq(readCount, readsAfterShow,
            "spell text updates after the close read nothing")
    end)
end

return tests
