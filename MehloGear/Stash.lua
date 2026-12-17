-- This file schedules and publishes the stash index: what a character
-- could wear from the bags and banks of every alt. Building touches the
-- client (item info, tooltips), so all of it is sliced against a step
-- budget, deferred out of combat, and routed through Stash.Env so tests
-- can stub the world. Loading the file touches nothing: the frame is
-- only created when the client exists.

local _, ns = ...

local Stash = {}
ns.Stash = Stash

Stash.STEP_BUDGET_MS = 6
Stash.DELAY = 1

-- The last finished build: [guid] = { [slot] = candidates }.
local index = {}
local job
local scheduled = false
local dirty = false
local lastMarker
local pending = {}
-- Items a build already asked the client about, across builds. An item
-- the client can never resolve must not loop the rebuild forever: once
-- asked, later builds stay silent about it until a failed answer clears
-- the memory and the next build asks again.
local asked = {}

-- One shared empty answer so every "nothing here" read returns the very
-- same table and callers can compare identity instead of copying.
local EMPTY = {}

-- All client and saved-data access funnels through this one table of
-- closures. It only builds closures: nothing is read until a field is
-- called, so calling it per use stays cheap.
function Stash.Env()
    local api

    local env = {}

    env.gearDB = ns.db
    env.bagsDB = _G.MehloBagsDB
    env.skillsDB = _G.MehloSkillsDB

    -- A missing lockdown function means the world is out of combat.
    env.inCombat = function()
        if _G.InCombatLockdown == nil then
            return false
        end
        return _G.InCombatLockdown() == true
    end

    if type(_G.C_Timer) == "table" and type(_G.C_Timer.After) == "function" then
        env.after = _G.C_Timer.After
    end

    if type(_G.debugprofilestop) == "function" then
        env.clock = _G.debugprofilestop
    else
        env.clock = function() return 0 end
    end

    env.now = function()
        if type(_G.time) == "function" then
            return _G.time()
        end
        return 0
    end

    -- The judge api is expensive, so it is built on the first verdict
    -- and then reused for the rest of this environment's life.
    env.judge = function(record, item)
        if not api then
            api = ns.Tooltip.JudgeApi()
        end
        return ns.Tooltip.JudgeAtOrAhead(api, record, item)
    end

    env.itemFacts = function(itemID, link)
        local item = _G.C_Item
        if type(item) ~= "table" or type(item.GetItemInfo) ~= "function" then
            return nil
        end
        local ok, name, itemLink, _, _, minLevel, _, _, _, equipLoc, _, _, classID, subclassID, bindType =
            pcall(item.GetItemInfo, link or itemID)
        -- An uncached item returns no name; asking again later is what
        -- request() is for. A link the client cannot resolve (battle pet
        -- links and the like) can still resolve by raw id, so retry once
        -- with the id before giving up.
        if (not ok or type(name) ~= "string") and type(link) == "string" then
            ok, name, itemLink, _, _, minLevel, _, _, _, equipLoc, _, _, classID, subclassID, bindType =
                pcall(item.GetItemInfo, itemID)
        end
        if not ok or type(name) ~= "string" then
            return nil
        end
        local facts = {}
        if type(itemLink) == "string" then
            facts.link = itemLink
        end
        if type(equipLoc) == "string" then
            facts.equipLoc = equipLoc
        end
        if type(minLevel) == "number" then
            facts.minLevel = minLevel
        end
        if type(classID) == "number" then
            facts.classID = classID
        end
        if type(subclassID) == "number" then
            facts.subclassID = subclassID
        end
        if type(bindType) == "number" then
            facts.bindType = bindType
        end
        return facts
    end

    env.itemName = function(itemID)
        local item = _G.C_Item
        if type(item) ~= "table" or type(item.GetItemInfo) ~= "function" then
            return nil
        end
        local ok, name = pcall(item.GetItemInfo, itemID)
        if ok and type(name) == "string" then
            return name
        end
        return nil
    end

    env.request = function(itemID)
        local item = _G.C_Item
        if type(item) == "table" and type(item.RequestLoadItemDataByID) == "function" then
            pcall(item.RequestLoadItemDataByID, itemID)
        end
    end

    env.onChange = function()
        if ns.UI and ns.UI.Refresh then
            ns.UI.Refresh()
        end
    end

    return env
end

-- The public read face: everything answers from the last finished build
-- and never nil, so tooltip and UI code need no guards.

function Stash.Candidates(guid, slot)
    local character = index[guid]
    if type(character) ~= "table" then
        return EMPTY
    end
    local candidates = character[slot]
    if type(candidates) ~= "table" then
        return EMPTY
    end
    return candidates
end

-- The glow lights only for an upgrade the character can wear now; candidates
-- gated to a future level stay visible in the hover text via Stash.Lines.
function Stash.HasUpgrade(guid, slot)
    for _, candidate in ipairs(Stash.Candidates(guid, slot)) do
        if type(candidate) == "table" and candidate.atLevel == nil then
            return true
        end
    end
    return false
end

function Stash.Lines(guid, slot)
    return ns.StashText.Lines(Stash.Candidates(guid, slot))
end

-- A burst of triggers collapses into one timer, so five bag updates
-- cost one rebuild instead of five.

function Stash.Request()
    if scheduled then
        return
    end
    scheduled = true
    local env = Stash.Env()
    if type(env.after) == "function" then
        env.after(Stash.DELAY, Stash.Start)
    else
        Stash.Start()
    end
end

function Stash.Start()
    scheduled = false
    local env = Stash.Env()
    if env.inCombat() then
        dirty = true
        return
    end
    if job then
        dirty = true
        return
    end
    if type(env.gearDB) ~= "table" then
        return
    end
    pending = {}
    local ctx = {
        characters = env.gearDB.characters,
        holdings = ns.StashData.Holdings(env.bagsDB),
        holdingsKnown = type(env.bagsDB) == "table",
        recipes = ns.StashData.Recipes(env.skillsDB),
        judge = function(record, item)
            local verdict, atLevel = env.judge(record, item)
            -- Past the budget, hand control back; the next slice resumes
            -- here. The yield comes after the judge call, so every slice
            -- completes at least one judge call. `job` is the file-local,
            -- read at call time; canYield is false outside a resume.
            if job and job.canYield and type(env.after) == "function"
                and env.clock() - job.sliceStart >= Stash.STEP_BUDGET_MS then
                coroutine.yield()
            end
            return verdict, atLevel
        end,
        itemFacts = env.itemFacts,
        itemName = env.itemName,
        request = function(itemID)
            -- An id asked in an earlier build is still waited on, so
            -- its arrival must still wake a rebuild even when this
            -- build does not ask about it again.
            pending[itemID] = true
            if asked[itemID] then
                return
            end
            asked[itemID] = true
            env.request(itemID)
        end,
        now = env.now(),
    }
    job = {
        env = env,
        ctx = ctx,
        targets = ns.StashIndex.Targets(ctx.characters),
        pos = 1,
        result = {},
        paused = false,
        co = nil,
        canYield = false,
        sliceStart = 0,
    }
    Stash.Step()
end

-- One slice of the build. The index is only swapped in when the whole
-- build finishes, so readers never see a half-built answer. A slice may
-- also end inside a target's work, when the judge wrapper yields because
-- the budget ran out mid-target.

function Stash.Step()
    if not job then
        return
    end
    local env = job.env
    local t0 = env.clock()
    job.sliceStart = t0
    while job.pos <= #job.targets do
        if env.inCombat() then
            -- Progress is kept: the next regen resumes this same job.
            job.paused = true
            return
        end
        local target = job.targets[job.pos]
        if job.co == nil then
            job.co = coroutine.create(function() return ns.StashIndex.ForTarget(job.ctx, target, job.targets) end)
        end
        job.canYield = true
        local ok, value = coroutine.resume(job.co)
        job.canYield = false
        if not ok then
            -- A thrown error costs this target its candidates, never the build.
            job.result[target.guid] = {}
            job.co = nil
            job.pos = job.pos + 1
        elseif coroutine.status(job.co) == "dead" then
            if type(value) == "table" then
                job.result[target.guid] = value
            else
                job.result[target.guid] = {}
            end
            job.co = nil
            job.pos = job.pos + 1
        else
            -- Suspended inside the target: budget spent; come back next tick.
            env.after(0, Stash.Step)
            return
        end
        if job.pos <= #job.targets and type(env.after) == "function" and env.clock() - t0 >= Stash.STEP_BUDGET_MS then
            env.after(0, Stash.Step)
            return
        end
    end
    index = job.result
    job = nil
    pcall(env.onChange)
    if dirty then
        dirty = false
        Stash.Request()
    end
end

-- Leaving combat resumes a paused job where it stopped, or runs a build
-- that combat had refused to start.

function Stash.OnRegenEnabled()
    if job and job.paused then
        job.paused = false
        Stash.Step()
    elseif dirty and not job then
        dirty = false
        Stash.Request()
    end
end

-- Polling compares one cheap marker over the saved data instead of
-- diffing the data itself.

function Stash.Poll()
    local env = Stash.Env()
    -- Without a gear database there is nothing to build; do not latch a
    -- marker here, or a later real change could look unchanged.
    if type(env.gearDB) ~= "table" then
        return
    end
    local marker = ns.StashData.Marker(env.bagsDB, env.skillsDB)
    if marker ~= lastMarker then
        lastMarker = marker
        Stash.Request()
    end
end

-- The client answers GET_ITEM_INFO_RECEIVED for every item in the game;
-- only ids a build actually asked about may trigger a rebuild, and a
-- failed answer means the data is still missing.

function Stash.OnItemInfo(itemID, success)
    if success == false then
        -- A failed answer clears the memory, so the next build asks
        -- again; a successful answer keeps it.
        asked[itemID] = nil
    end
    if pending[itemID] then
        pending[itemID] = nil
        if success ~= false then
            Stash.Request()
        end
    end
end

if type(_G.CreateFrame) == "function" then
    local frame = _G.CreateFrame("Frame")
    frame:RegisterEvent("PLAYER_REGEN_ENABLED")
    frame:RegisterEvent("GET_ITEM_INFO_RECEIVED")
    frame:SetScript("OnEvent", function(_, event, arg1, arg2)
        if event == "PLAYER_REGEN_ENABLED" then
            Stash.OnRegenEnabled()
        elseif event == "GET_ITEM_INFO_RECEIVED" then
            Stash.OnItemInfo(arg1, arg2)
        end
    end)
end
