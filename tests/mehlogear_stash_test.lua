local _ = ...

-- Scheduling and public-face tests for MehloGear/Stash.lua: the Stash.lua
-- module keeps its state in file-locals, so every test loads a fresh
-- namespace of the addon files and drives the scheduler through a stub
-- environment, checking request coalescing, combat deferral, sliced
-- builds, error containment, change polling and the load-time wiring.

local TAR = "Player-100-0000000A"
local BANK = "Player-100-0000000B"
local AAA = "Player-100-0000000C"

-- Load the addon files the way WoW does, into a private namespace so
-- each test starts from clean file-local state. CreateFrame is hidden
-- while loading unless a stub is passed in, so no frame is made.
local function freshNs(frameStub)
    local savedFrame = _G.CreateFrame
    local wiring = nil
    if frameStub then
        wiring = { events = {}, scripts = {} }
        _G.CreateFrame = function()
            return {
                RegisterEvent = function(_, event)
                    wiring.events[#wiring.events + 1] = event
                end,
                SetScript = function(_, name, handler)
                    wiring.scripts[name] = handler
                end,
            }
        end
    else
        _G.CreateFrame = nil
    end
    local ns = {}
    for _, file in ipairs({ "Data.lua", "Tooltip.lua", "StashData.lua", "StashIndex.lua", "StashText.lua", "Stash.lua" }) do
        local chunk = loadfile("MehloGear/" .. file)
        assert(chunk, "cannot load MehloGear/" .. file)
        chunk("MehloGear", ns)
    end
    _G.CreateFrame = savedFrame
    return ns, wiring
end

-- One stub environment: three Horde characters on server 100, one unbound
-- chest item in the bank alt's bags, and a judge that calls item 1 an
-- upgrade for Tar in slot 5 and nothing else.
local function makeEnv()
    local env = {}
    env.gearDB = {
        characters = {
            [TAR] = { guid = TAR, name = "Tar", faction = "Horde", class = "WARRIOR", level = 30, slots = {} },
            [BANK] = { guid = BANK, name = "Bank Alt", faction = "Horde", class = "WARRIOR", level = 30, slots = {} },
            [AAA] = { guid = AAA, name = "Aaa Alt", faction = "Horde", class = "WARRIOR", level = 30, slots = {} },
        },
    }
    env.bagsDB = {
        characters = {
            [BANK] = { lastSeen = 100, bagItems = { { itemID = 1, count = 1, isBound = false } }, bankItems = {} },
        },
    }
    env.skillsDB = { characters = {} }
    env.combat = false
    env.inCombat = function() return env.combat end
    env.queue = {}
    env.after = function(delay, fn)
        env.queue[#env.queue + 1] = { delay = delay, fn = fn }
    end
    env.flush = function()
        while #env.queue > 0 do
            local entry = table.remove(env.queue, 1)
            entry.fn()
        end
    end
    env.ticks = 0
    env.clockStep = 0
    env.clock = function()
        env.ticks = env.ticks + env.clockStep
        return env.ticks
    end
    env.now = function() return 1000 end
    env.itemFacts = function(id, link)
        return { link = "[I" .. id .. "]", equipLoc = "INVTYPE_CHEST", minLevel = 10, classID = 4, subclassID = 3 }
    end
    env.itemName = function(id) return "Item" .. id end
    env.request = function(id)
        env.requested[#env.requested + 1] = id
    end
    env.judged = 0
    env.changes = 0
    env.requested = {}
    env.judge = function(record, item)
        env.judged = env.judged + 1
        if record.guid == TAR and item.itemID == 1 then
            return { verdict = "upgrade", slot = 5, percent = 0.1 }
        end
        return nil
    end
    env.onChange = function() env.changes = env.changes + 1 end
    return env
end

-- A fresh namespace wired to a fresh environment.
local function fresh(frameStub)
    local ns, wiring = freshNs(frameStub)
    local env = makeEnv()
    ns.Stash.Env = function() return env end
    return ns, env, wiring
end

-- Run only the timer at the head of the queue.
local function runHead(env)
    local entry = table.remove(env.queue, 1)
    entry.fn()
    return entry
end

local tests = {}

-- 1. Before any build the read API is empty and never nil, and unknown
-- guids and slots all share the very same empty table.
function tests.EmptyBeforeBuild(_, assert_eq)
    local ns = fresh()
    local a = ns.Stash.Candidates(TAR, 5)
    assert_eq(type(a), "table", "candidates is a table")
    assert_eq(#a, 0, "candidates empty before any build")
    assert_eq(ns.Stash.Candidates("Player-100-FFFF", 1) == a, true, "unknown guid shares the empty table")
    assert_eq(ns.Stash.Candidates("Player-100-FFFE", 2) == a, true, "unknown slot shares the empty table")
    assert_eq(ns.Stash.HasUpgrade(TAR, 5), false, "no upgrade before any build")
    local lines = ns.Stash.Lines(TAR, 5)
    assert_eq(type(lines), "table", "lines is a table")
    assert_eq(#lines, 0, "no lines before any build")
end

-- 2. A burst of requests collapses into one delayed rebuild, and the
-- finished build names the bank alt's bags as the source.
function tests.RequestCoalesces(_, assert_eq)
    local ns, env = fresh()
    ns.Stash.Request()
    ns.Stash.Request()
    ns.Stash.Request()
    assert_eq(#env.queue, 1, "three requests queue exactly one timer")
    assert_eq(env.queue[1].delay, ns.Stash.DELAY, "timer waits Stash.DELAY")
    assert_eq(env.queue[1].fn, ns.Stash.Start, "timer runs Stash.Start")
    assert_eq(env.judged, 0, "nothing built before the timer runs")
    env.flush()
    assert_eq(ns.Stash.HasUpgrade(TAR, 5), true, "the delayed rebuild happened")
    assert_eq(env.changes, 1, "onChange fired once")
    local lines = ns.Stash.Lines(TAR, 5)
    assert_eq(lines[1].text, "Better in your stash: [I1] - Bank Alt's bags, +10%", "upgrade line wording")
end

-- 3. While in combat a request does no work at all; the deferred dirty
-- state rebuilds once combat ends.
function tests.CombatDefers(_, assert_eq)
    local ns, env = fresh()
    env.combat = true
    ns.Stash.Request()
    env.flush()
    assert_eq(env.judged, 0, "nothing judged in combat")
    assert_eq(env.changes, 0, "nothing built in combat")
    env.combat = false
    ns.Stash.OnRegenEnabled()
    assert_eq(#env.queue, 1, "leaving combat schedules the deferred rebuild")
    env.flush()
    assert_eq(ns.Stash.HasUpgrade(TAR, 5), true, "built after combat")
end

-- 4. Without a timer facility the build runs synchronously.
function tests.NoTimerRunsAtOnce(_, assert_eq)
    local ns, env = fresh()
    env.after = nil
    ns.Stash.Request()
    assert_eq(ns.Stash.HasUpgrade(TAR, 5), true, "built synchronously without a timer")
    assert_eq(#env.queue, 0, "no timer was queued")
end

-- 5. With a slow clock every slice busts the budget after one target,
-- combat pauses the job mid-way, and leaving combat resumes it where it
-- stopped; targets run in display-name order.
function tests.SlicesAndResumesAfterCombat(_, assert_eq)
    local ns, env = fresh()
    env.clockStep = 10 -- every clock read costs 10 ms, past the 6 ms budget
    ns.Stash.Request()
    local start = runHead(env)
    assert_eq(start.delay, ns.Stash.DELAY, "the start timer fired")
    assert_eq(env.judged, 1, "only the first target was judged in the first slice")
    assert_eq(#env.queue, 1, "the slice queued a follow-up timer")
    assert_eq(env.queue[1].delay, 0, "follow-up slices run without delay")
    env.combat = true
    runHead(env)
    assert_eq(env.judged, 1, "the paused slice judged nothing more")
    assert_eq(#env.queue, 0, "a paused job queues no timer")
    assert_eq(ns.Stash.HasUpgrade(TAR, 5), false, "the index is not replaced mid-job")
    env.combat = false
    ns.Stash.OnRegenEnabled()
    env.flush()
    assert_eq(env.judged, 3, "the resumed job judged all three targets")
    assert_eq(ns.Stash.HasUpgrade(TAR, 5), true, "built after the resume")
    assert_eq(env.changes, 1, "onChange fired once for the resumed build")
end

-- 6. A request that lands while a job is running does not restart it; it
-- marks the state dirty and the finished job reruns itself.
function tests.RequestDuringJobReruns(_, assert_eq)
    local ns, env = fresh()
    env.clockStep = 10
    ns.Stash.Request()
    local start = runHead(env)
    assert_eq(env.judged, 1, "the job started and sliced once")
    ns.Stash.Request()
    -- the queue now holds the continuing Step and the new Start timer
    for i, entry in ipairs(env.queue) do
        if entry.delay == ns.Stash.DELAY then
            table.remove(env.queue, i)
            entry.fn() -- Start while a job runs only marks dirty
            break
        end
    end
    assert_eq(env.judged, 1, "the request during the job restarted nothing")
    env.flush()
    assert_eq(env.changes, 2, "the rerun finished with its own onChange")
    assert_eq(ns.Stash.HasUpgrade(TAR, 5), true, "the index is still built")
end

-- 7. A judge that throws is contained per target: the build still
-- finishes, but the target it failed for keeps no candidates.
function tests.JudgeErrorIsContained(_, assert_eq)
    local ns, env = fresh()
    env.judge = function() error("boom") end
    ns.Stash.Request()
    env.flush()
    assert_eq(env.changes, 1, "the build still finished")
    assert_eq(ns.Stash.HasUpgrade(TAR, 5), false, "no candidates survive a thrown judge")
end

-- 7a. A slot whose only candidate is an upgrade at a later level keeps the
-- candidate for the hover text but does not count as an upgrade for the glow.
function tests.FutureLevelOnlySlotDoesNotGlow(_, assert_eq)
    local ns, env = fresh()
    env.judge = function(record, item)
        if record.guid == TAR and item.itemID == 1 then
            return { verdict = "upgrade", slot = 5, percent = 0.1 }, 22
        end
        return nil
    end
    ns.Stash.Request()
    env.flush()
    assert_eq(#ns.Stash.Candidates(TAR, 5), 1, "the future-level candidate is kept for the hover")
    assert_eq(ns.Stash.Candidates(TAR, 5)[1].atLevel, 22, "the candidate carries its level")
    assert_eq(ns.Stash.HasUpgrade(TAR, 5), false, "a future-level only slot does not glow")
end

-- 7b. A candidate the character can wear now lights the glow.
function tests.WearableNowSlotGlows(_, assert_eq)
    local ns, env = fresh()
    env.judge = function(record, item)
        if record.guid == TAR and item.itemID == 1 then
            return { verdict = "upgrade", slot = 5, percent = 0.1 }
        end
        return nil
    end
    ns.Stash.Request()
    env.flush()
    assert_eq(#ns.Stash.Candidates(TAR, 5), 1, "one candidate")
    assert_eq(ns.Stash.HasUpgrade(TAR, 5), true, "a wearable-now slot glows")
end

-- 7c. When a slot holds a future-level and a wearable-now candidate the glow
-- is on, and the future-level candidate stays in the list.
function tests.MixedSlotGlowsAndKeepsBothLines(_, assert_eq)
    local ns, env = fresh()
    env.bagsDB.characters[BANK].bagItems[2] = { itemID = 2, count = 1, isBound = false }
    env.judge = function(record, item)
        if record.guid == TAR and item.itemID == 1 then
            return { verdict = "upgrade", slot = 5, percent = 0.3 }, 22
        end
        if item.itemID == 2 then
            return { verdict = "upgrade", slot = 5, percent = 0.1 }
        end
        return nil
    end
    ns.Stash.Request()
    env.flush()
    assert_eq(#ns.Stash.Candidates(TAR, 5), 2, "both candidates are kept")
    assert_eq(ns.Stash.HasUpgrade(TAR, 5), true, "the wearable-now item lights the glow")
    assert_eq(ns.Stash.Candidates(TAR, 5)[1].itemID, 2, "the wearable-now item ranks first")
    assert_eq(ns.Stash.Candidates(TAR, 5)[2].atLevel, 22, "the future-level item stays in the list")
end

-- 8. Poll compares the saved-data marker and only asks for a rebuild when
-- bags or skills actually changed.
function tests.PollRequestsOnChange(_, assert_eq)
    local ns, env = fresh()
    ns.Stash.Poll()
    assert_eq(#env.queue, 1, "the first poll requests a build")
    env.flush()
    assert_eq(ns.Stash.HasUpgrade(TAR, 5), true, "the poll built the index")
    ns.Stash.Poll()
    assert_eq(#env.queue, 0, "unchanged data requests nothing")
    env.bagsDB.characters[BANK].lastSeen = 200
    ns.Stash.Poll()
    assert_eq(#env.queue, 1, "a bags change requests again")
    env.flush()
    env.skillsDB.characters[BANK] = { professions = { ["Cook"] = { recipesSeen = 5, recipes = {} } } }
    ns.Stash.Poll()
    assert_eq(#env.queue, 1, "a skills change requests again")
    env.flush()
end

-- 9. OnItemInfo only reacts to item ids a build actually asked the client
-- for, and a failed answer never schedules anything.
function tests.OnItemInfoRequestsOnlyPending(_, assert_eq)
    local ns, env = fresh()
    env.itemFacts = function(id, link)
        if id == 1 then
            return nil
        end
        return { link = "[I" .. id .. "]", equipLoc = "INVTYPE_CHEST", minLevel = 10, classID = 4, subclassID = 3 }
    end
    ns.Stash.Request()
    env.flush()
    assert_eq(#env.requested > 0, true, "the build asked the client for item data")
    for _, id in ipairs(env.requested) do
        assert_eq(id, 1, "only item 1 was requested")
    end
    ns.Stash.OnItemInfo(99, true)
    assert_eq(#env.queue, 0, "an id nobody asked about queues nothing")
    ns.Stash.OnItemInfo(1, false)
    assert_eq(#env.queue, 0, "a failed answer queues nothing")
    ns.Stash.Request()
    env.flush()
    ns.Stash.OnItemInfo(1, true)
    assert_eq(#env.queue, 1, "a successful answer for a pending id queues a rebuild")
end

-- 10. The default Env wraps the real client globals, copying only the
-- fields it trusts and staying safe when the globals are missing.
function tests.EnvDefaultFacts(_, assert_eq)
    local ns = freshNs()
    local saved = {}
    local function set(name, value)
        if not saved[name] then
            saved[name] = { name = name, value = _G[name] }
        end
        _G[name] = value
    end

    local requested = {}
    local cachedInfo = function()
        return "Name", "|cffffffff|Hitem:5|h[Name]|h|r", 2, 20, 11, "Armor", "Plate", 1,
            "INVTYPE_CHEST", 111, 0, 4, 4, 2
    end
    set("C_Item", {
        GetItemInfo = cachedInfo,
        RequestLoadItemDataByID = function(id)
            requested[#requested + 1] = id
        end,
    })
    set("MehloBagsDB", { characters = {} })
    set("MehloSkillsDB", { characters = {} })

    local env = ns.Stash.Env()
    local facts = env.itemFacts(5, "item:5")
    assert_eq(facts.link, "|cffffffff|Hitem:5|h[Name]|h|r", "link copied from GetItemInfo")
    assert_eq(facts.equipLoc, "INVTYPE_CHEST", "equipLoc copied from GetItemInfo")
    assert_eq(facts.minLevel, 11, "minLevel copied from GetItemInfo")
    assert_eq(facts.classID, 4, "classID copied from GetItemInfo")
    assert_eq(facts.subclassID, 4, "subclassID copied from GetItemInfo")
    assert_eq(facts.bindType, 2, "bindType copied from GetItemInfo")

    _G.C_Item.GetItemInfo = function() return nil end
    assert_eq(env.itemFacts(5, "item:5"), nil, "an uncached item gives nil facts")

    _G.C_Item.GetItemInfo = cachedInfo
    assert_eq(env.itemName(5), "Name", "itemName comes from GetItemInfo")
    env.request(5)
    assert_eq(requested[1], 5, "request calls RequestLoadItemDataByID")

    set("C_Item", nil)
    assert_eq(env.itemFacts(5, "item:5"), nil, "missing C_Item gives nil facts")
    assert_eq(env.itemName(5), nil, "missing C_Item gives nil name")
    env.request(6) -- must not raise without C_Item

    assert_eq(env.inCombat(), false, "a missing InCombatLockdown counts as not in combat")
    set("InCombatLockdown", function() return true end)
    assert_eq(env.inCombat(), true, "InCombatLockdown true means in combat")
    set("InCombatLockdown", function() return false end)
    assert_eq(env.inCombat(), false, "InCombatLockdown false means not in combat")

    set("time", function() return 77 end)
    assert_eq(env.now(), 77, "now reads the client clock")
    set("time", nil)
    assert_eq(env.now(), 0, "a missing clock reads as zero")

    for _, record in pairs(saved) do
        _G[record.name] = record.value
    end
end

-- 11. Loading with a real CreateFrame wires exactly the two stash events,
-- and the handler is safe to fire on a clean, job-less state.
function tests.FrameWiring(_, assert_eq)
    local ns, _, wiring = fresh(true)
    assert_eq(type(ns.Stash), "table", "Stash.lua installed its API")
    assert_eq(#wiring.events, 2, "exactly two events registered")
    local names = { wiring.events[1], wiring.events[2] }
    table.sort(names)
    assert_eq(names[1], "GET_ITEM_INFO_RECEIVED", "item info event registered")
    assert_eq(names[2], "PLAYER_REGEN_ENABLED", "regen event registered")
    local handler = wiring.scripts.OnEvent
    assert_eq(type(handler), "function", "an OnEvent script was set")
    local frame = {}
    local ok, err = pcall(handler, frame, "PLAYER_REGEN_ENABLED")
    assert_eq(ok, true, "regen handler is safe on a clean state: " .. tostring(err))
    ok, err = pcall(handler, frame, "GET_ITEM_INFO_RECEIVED", 1, true)
    assert_eq(ok, true, "item info handler is safe on a clean state: " .. tostring(err))
end

-- 12. The judge wrapper slices in the MIDDLE of one target's work: the
-- first slice stops after a single judge call, the next resumes exactly
-- there, and the flushed build still ends up complete and correct. All
-- three targets share the bank alt's three unbound items, so a full build
-- judges nine times, and equal gains tie-break by holder then item id.
function tests.YieldsInsideATarget(_, assert_eq)
    local ns, env = fresh()
    env.clockStep = 10
    env.bagsDB.characters[BANK].bagItems = {
        { itemID = 1, count = 1, isBound = false },
        { itemID = 2, count = 1, isBound = false },
        { itemID = 3, count = 1, isBound = false },
    }
    env.judge = function(record, item)
        env.judged = env.judged + 1
        if record.guid == TAR and item.itemID >= 1 and item.itemID <= 3 then
            return { verdict = "upgrade", slot = 5, percent = 0.1 }
        end
        return nil
    end
    ns.Stash.Request()
    runHead(env)
    assert_eq(env.judged, 1, "the first slice stopped after one judge call")
    assert_eq(#env.queue, 1, "the mid-target slice queued a follow-up timer")
    assert_eq(env.queue[1].delay, 0, "the follow-up slice runs without delay")
    runHead(env)
    assert_eq(env.judged, 2, "the resumed slice judged exactly one more")
    assert_eq(#env.queue, 1, "the resumed slice queued its own follow-up")
    env.flush()
    assert_eq(env.judged, 9, "the flushed build judged all nine items")
    assert_eq(env.changes, 1, "onChange fired once for the finished build")
    local candidates = ns.Stash.Candidates(TAR, 5)
    assert_eq(#candidates, 3, "Tar's slot 5 kept all three candidates")
    assert_eq(candidates[1].itemID, 1, "the first candidate is item 1")
    assert_eq(candidates[2].itemID, 2, "the second candidate is item 2")
    assert_eq(candidates[3].itemID, 3, "the third candidate is item 3")
end

-- 13. Yields inside a target do not change what the build computes: a
-- sliced build and an unsliced one judge the same nine items and publish
-- the same three Tar candidates in the same order.
function tests.SameResultWithOrWithoutYields(_, assert_eq)
    local nsA, envA = fresh()
    envA.bagsDB.characters[BANK].bagItems = {
        { itemID = 1, count = 1, isBound = false },
        { itemID = 2, count = 1, isBound = false },
        { itemID = 3, count = 1, isBound = false },
    }
    envA.judge = function(record, item)
        envA.judged = envA.judged + 1
        if record.guid == TAR and item.itemID >= 1 and item.itemID <= 3 then
            return { verdict = "upgrade", slot = 5, percent = 0.1 }
        end
        return nil
    end
    nsA.Stash.Request()
    envA.flush()
    assert_eq(envA.judged, 9, "the unsliced build judged nine items")

    local nsB, envB = fresh()
    envB.clockStep = 10
    envB.bagsDB.characters[BANK].bagItems = {
        { itemID = 1, count = 1, isBound = false },
        { itemID = 2, count = 1, isBound = false },
        { itemID = 3, count = 1, isBound = false },
    }
    envB.judge = function(record, item)
        envB.judged = envB.judged + 1
        if record.guid == TAR and item.itemID >= 1 and item.itemID <= 3 then
            return { verdict = "upgrade", slot = 5, percent = 0.1 }
        end
        return nil
    end
    nsB.Stash.Request()
    envB.flush()
    assert_eq(envB.judged, 9, "the sliced build judged the same nine items")

    local a, b = nsA.Stash.Candidates(TAR, 5), nsB.Stash.Candidates(TAR, 5)
    assert_eq(#a, 3, "the unsliced build published three candidates")
    assert_eq(#b, 3, "the sliced build published three candidates")
    for i = 1, 3 do
        assert_eq(b[i].itemID, a[i].itemID, "candidate " .. i .. " matches between builds")
    end
end

-- 14. Combat strikes in the middle of one target's work: the paused job
-- queues nothing and leaves the old index untouched, and leaving combat
-- resumes the very same job where the judge call stopped.
function tests.CombatPausesMidTarget(_, assert_eq)
    local ns, env = fresh()
    env.clockStep = 10
    env.bagsDB.characters[BANK].bagItems = {
        { itemID = 1, count = 1, isBound = false },
        { itemID = 2, count = 1, isBound = false },
        { itemID = 3, count = 1, isBound = false },
    }
    env.judge = function(record, item)
        env.judged = env.judged + 1
        if record.guid == TAR and item.itemID >= 1 and item.itemID <= 3 then
            return { verdict = "upgrade", slot = 5, percent = 0.1 }
        end
        return nil
    end
    ns.Stash.Request()
    runHead(env)
    assert_eq(env.judged, 1, "the first slice judged once before the pause")
    env.combat = true
    runHead(env)
    assert_eq(env.judged, 1, "the paused slice judged nothing more")
    assert_eq(#env.queue, 0, "a paused job queues no timer")
    assert_eq(ns.Stash.HasUpgrade(TAR, 5), false, "the index is not replaced mid-job")
    env.combat = false
    ns.Stash.OnRegenEnabled()
    env.flush()
    assert_eq(env.judged, 9, "the resumed job judged the rest of the items")
    assert_eq(ns.Stash.HasUpgrade(TAR, 5), true, "the index was built after the resume")
    assert_eq(env.changes, 1, "onChange fired once for the resumed build")
end

-- 15. A poll without a gear database must not latch the marker: the
-- first poll changes nothing, and the poll after the database appears
-- still requests the one build.
function tests.PollLatchesOnlyWhenBuilt(_, assert_eq)
    local ns, env = fresh()
    local saved = env.gearDB
    env.gearDB = nil
    ns.Stash.Poll()
    assert_eq(#env.queue, 0, "a poll without a gear database requests nothing")
    env.gearDB = saved
    ns.Stash.Poll()
    assert_eq(#env.queue, 1, "the poll after the database appeared requests a build")
    env.flush()
    assert_eq(env.changes, 1, "the build happened")
end

-- 16. An item the client can never resolve is asked about only once, so
-- the rebuild loop stops; a failed answer clears the memory and the next
-- build asks again.
function tests.UncachedItemIsAskedOnlyOnce(_, assert_eq)
    local ns, env = fresh()
    env.itemFacts = function(id, link)
        if id == 1 then
            return nil
        end
        return { link = "[I" .. id .. "]", equipLoc = "INVTYPE_CHEST", minLevel = 10, classID = 4, subclassID = 3 }
    end
    local function count()
        local n = 0
        for _, id in ipairs(env.requested) do
            if id == 1 then
                n = n + 1
            end
        end
        return n
    end
    ns.Stash.Request()
    env.flush()
    assert_eq(count(), 1, "the first build asked once")
    ns.Stash.OnItemInfo(1, true)
    env.flush()
    assert_eq(count(), 1, "the rebuild did not ask again")
    assert_eq(env.changes <= 2, true, "no endless rebuild loop")
    ns.Stash.OnItemInfo(1, false)
    ns.Stash.Request()
    env.flush()
    assert_eq(count(), 2, "a failed answer makes the next build ask again")
end

-- 17. The default itemFacts falls back to the raw item id when the link
-- itself cannot be resolved (battle pet links).
function tests.ItemFactsFallsBackToItemID(_, assert_eq)
    local ns = freshNs()
    local saved = _G.C_Item
    _G.C_Item = {
        GetItemInfo = function(arg)
            if type(arg) == "string" and arg:sub(1, 11) == "|Hbattlepet" then
                return nil
            end
            return "Name", "|cffffffff|Hitem:77|h[Name]|h|r", nil, nil, 1, nil, nil, nil,
                "INVTYPE_CHEST", nil, nil, 4, 3, 2
        end,
    }
    local env = ns.Stash.Env()
    local facts = env.itemFacts(77, "|Hbattlepet:77|h[Pet]|h")
    _G.C_Item = saved
    assert_eq(type(facts), "table", "the fallback produced facts")
    assert_eq(facts.equipLoc, "INVTYPE_CHEST", "the facts came from the id lookup")
end

-- 18. Two uncached items are waited on across builds: when one arrives
-- and wakes a rebuild, the rebuild does not ask again but still waits on
-- the other, so its own later arrival wakes the rebuild after it.
function tests.SecondUncachedItemStillWakesRebuild(_, assert_eq)
    local ns, env = fresh()
    local arrived = {}
    env.itemFacts = function(id, link)
        if not arrived[id] then
            return nil
        end
        return { link = "[I" .. id .. "]", equipLoc = "INVTYPE_CHEST", minLevel = 10, classID = 4, subclassID = 3 }
    end
    env.bagsDB.characters[BANK].bagItems = {
        { itemID = 1, count = 1, isBound = false },
        { itemID = 2, count = 1, isBound = false },
    }
    local function count(id)
        local n = 0
        for _, requested in ipairs(env.requested) do
            if requested == id then
                n = n + 1
            end
        end
        return n
    end
    ns.Stash.Request()
    env.flush()
    assert_eq(count(1), 1, "the first build asked about item 1 once")
    assert_eq(count(2), 1, "the first build asked about item 2 once")
    arrived[1] = true
    ns.Stash.OnItemInfo(1, true)
    env.flush()
    assert_eq(count(1), 1, "the rebuild did not ask about item 1 again")
    assert_eq(count(2), 1, "the rebuild did not ask about item 2 again")
    arrived[2] = true
    local before = env.changes
    ns.Stash.OnItemInfo(2, true)
    assert_eq(#env.queue, 1, "the second arrival queued a rebuild")
    env.flush()
    assert_eq(env.changes, before + 1, "the second arrival ran its rebuild")
end

return tests
