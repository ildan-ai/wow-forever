-- Failing tests for the missing item-name redraw in MehloFishing.
--
-- Bug: the fishing window shows "item 6289" for a fish whose name the client
-- has not cached yet, and when the name finally arrives (GET_ITEM_INFO_RECEIVED)
-- the open window is never repainted.
--
-- Expected source changes:
--   Core.OnEvent("GET_ITEM_INFO_RECEIVED") with ns.db set: a failed load
--   (success false) returns at once, with no evaluate and no redraw. Every
--   other load does not evaluate per event: it queues ONE pass, so when
--   _G.C_Timer.After is a function the first pending event schedules one
--   C_Timer.After(0.2, fn); events arriving before fn runs schedule nothing;
--   running fn calls ns.Keys.Evaluate() once and then ns.Bar.Refresh() once,
--   after which the next event may schedule again. Without _G.C_Timer the
--   pass runs directly. Other events never queue a redraw.
--   Tabs.Context().nameOf(itemID) asks the client to load an uncached item
--   with _G.C_Item.GetItemInfo(itemID) (or _G.GetItemInfo when that is
--   absent) and returns its first return value.
--
-- Style follows tests/mehlofishing_core2_test.lua: addon files are loaded
-- into a fresh local ns with loadfile(path)("MehloFishing", ns); every _G
-- value a test sets is saved and restored even when the test fails.

local G = _G
local saved = {}
local function put(name, value)
    if saved[name] == nil then saved[name] = { has = G[name] ~= nil, old = G[name] } end
    G[name] = value
end
local function restoreAll()
    for name, r in pairs(saved) do
        if r.has then G[name] = r.old else G[name] = nil end
    end
    saved = {}
end

-- Run fn, always restoring every global it put, re-raising whatever it threw.
local function guarded(fn)
    local ok, err = pcall(fn)
    restoreAll()
    if not ok then error(err, 0) end
end

-- Recording frame for loading Core.lua: Core reads ns.Env.CreateFrames(),
-- which needs CreateFrame; a plain recorder suffices, only method names matter.
local function newFrame(kind, name, template)
    local f = { kind = kind, name = name, template = template, scripts = {}, attrs = {}, hooks = {} }
    setmetatable(f, { __index = function(t, method)
        return function(_, ...) t.calls[#t.calls + 1] = { method, ... }; return nil end
    end })
    f.calls = {}
    function f:SetScript(scriptName, handler) self.scripts[scriptName] = handler end
    function f:SetAttribute(attrName, v) self.attrs[attrName] = v end
    function f:HookScript(scriptName, handler) self.hooks[scriptName] = handler end
    function f:RegisterEvent(event) end
    return f
end

-- Load Data..Core into one fresh ns with a minimal fake client so loading does
-- not trip over missing globals. Returns fish, evaluateCalls, refreshCalls and
-- timers so each test can fire events and count what happened.
local function loadCoreWorld()
    local fish = {}
    local timers = {}
    local evaluateCalls = {}
    local refreshCalls = {}

    put("CreateFrame", function(kind, name, parent, template)
        return newFrame(kind, name, template)
    end)
    put("UIParent", newFrame("Frame", "UIParent"))
    put("WorldFrame", newFrame("Frame", "WorldFrame"))
    put("InCombatLockdown", function() return false end)
    put("GetCVar", function(n) return nil end)
    put("SetCVar", function() end)
    put("GetBindingKey", function(a) return nil end)
    put("SetOverrideBinding", function(frame, prio, key, a) end)
    put("SetOverrideBindingSpell", function(frame, prio, key, s) end)
    put("ClearOverrideBindings", function(frame) end)
    put("time", function() return 1000 end)

    for _, m in ipairs{ "Data", "Pick", "Catches", "Cvars", "Keys", "Env", "Core" } do
        local c = assert(loadfile("MehloFishing/" .. m .. ".lua"), m)
        c("MehloFishing", fish)
    end

    -- Core.lua reads ns.Keys, ns.Bar and ns.db at call time, so plain stubs
    -- with counters are installed right here after loading.
    fish.Keys = { Evaluate = function() evaluateCalls[#evaluateCalls + 1] = true end }
    fish.Bar = { Refresh = function() refreshCalls[#refreshCalls + 1] = true end }
    fish.db = {}
    return fish, timers, evaluateCalls, refreshCalls
end

return {
    -- Three item names arrive back to back while the window is open: the
    -- burst queues exactly one pass (one timer); nothing is evaluated or
    -- drawn until that timer fires, then exactly one Evaluate and one
    -- Refresh run.
    burst_of_item_names_redraws_once = function(_, assert_eq)
        guarded(function()
            local world = { scheduled = {} }
            put("C_Timer", { After = function(delay, fn)
                world.scheduled[#world.scheduled + 1] = { delay = delay, fn = fn }
            end })

            local fish, timers, evaluateCalls, refreshCalls = loadCoreWorld()
            timers = world.scheduled -- same table, named through the recorder

            fish.Core.OnEvent("GET_ITEM_INFO_RECEIVED", 6289)
            fish.Core.OnEvent("GET_ITEM_INFO_RECEIVED", 6290)
            fish.Core.OnEvent("GET_ITEM_INFO_RECEIVED", 6291)

            assert_eq(#evaluateCalls, 0, "no evaluate before the queued pass")
            assert_eq(#timers, 1, "one timer for the whole burst")
            assert_eq(#refreshCalls, 0, "nothing redrawn before the timer runs")

            timers[1].fn()
            assert_eq(#evaluateCalls, 1, "one evaluate for the whole burst")
            assert_eq(#refreshCalls, 1, "the recorded timer redraws once")
        end)
    end,

    -- A failed item load (success false) must return at once: no evaluate
    -- and no redraw, since re-asking a failed load would loop forever. A
    -- later successful load (success true) schedules exactly one timer.
    failed_item_load_queues_no_redraw = function(_, assert_eq)
        guarded(function()
            local world = { scheduled = {} }
            put("C_Timer", { After = function(delay, fn)
                world.scheduled[#world.scheduled + 1] = { delay = delay, fn = fn }
            end })

            local fish, timers, evaluateCalls, refreshCalls = loadCoreWorld()
            timers = world.scheduled -- same table, named through the recorder

            fish.Core.OnEvent("GET_ITEM_INFO_RECEIVED", 6289, false)
            assert_eq(#evaluateCalls, 0, "a failed load does not evaluate")
            assert_eq(#timers, 0, "a failed load queues no redraw")
            assert_eq(#refreshCalls, 0, "a failed load never refreshes")

            fish.Core.OnEvent("GET_ITEM_INFO_RECEIVED", 6289, true)
            assert_eq(#timers, 1, "the successful load schedules one timer")
        end)
    end,

    -- A second name arriving after the first redraw must be able to schedule
    -- again: two timers total, and running both draws twice.
    next_item_name_after_the_redraw_queues_again = function(_, assert_eq)
        guarded(function()
            local world = { scheduled = {} }
            put("C_Timer", { After = function(delay, fn)
                world.scheduled[#world.scheduled + 1] = { delay = delay, fn = fn }
            end })

            local fish, timers, evaluateCalls, refreshCalls = loadCoreWorld()
            timers = world.scheduled

            fish.Core.OnEvent("GET_ITEM_INFO_RECEIVED", 6289)
            timers[1].fn() -- first redraw ran
            fish.Core.OnEvent("GET_ITEM_INFO_RECEIVED", 6290)

            assert_eq(#timers, 2, "the next event may schedule again")
            assert_eq(#refreshCalls, 1, "the first redraw already ran")

            timers[2].fn()
            assert_eq(#refreshCalls, 2, "both redraws run once each")
        end)
    end,

    -- No client timer means no deferral: the single event redraws at once.
    without_a_timer_the_window_redraws_at_once = function(_, assert_eq)
        guarded(function()
            put("C_Timer", nil)

            local fish, timers, evaluateCalls, refreshCalls = loadCoreWorld()

            fish.Core.OnEvent("GET_ITEM_INFO_RECEIVED", 6289)

            assert_eq(#evaluateCalls, 1, "the event still evaluates")
            assert_eq(#timers, 0, "no timer was scheduled")
            assert_eq(#refreshCalls, 1, "the window redraws straight away")
        end)
    end,

    -- Only GET_ITEM_INFO_RECEIVED queues a redraw: another event neither
    -- schedules a timer nor touches the bar.
    other_events_queue_no_redraw = function(_, assert_eq)
        guarded(function()
            local world = { scheduled = {} }
            put("C_Timer", { After = function(delay, fn)
                world.scheduled[#world.scheduled + 1] = { delay = delay, fn = fn }
            end })

            local fish, timers, evaluateCalls, refreshCalls = loadCoreWorld()
            timers = world.scheduled

            fish.Core.OnEvent("BAG_UPDATE_DELAYED")

            assert_eq(#timers, 0, "no timer queued for other events")
            assert_eq(#refreshCalls, 0, "no redraw queued for other events")
        end)
    end,

    -- An uncached name: GetItemNameByID answers nil, so nameOf asks the client
    -- to load the item by id and hands back what the load call returned.
    missing_name_asks_the_client_to_load_it = function(_, assert_eq)
        guarded(function()
            local requested = {}
            put("C_Item", {
                GetItemNameByID = function() return nil end,
                GetItemInfo = function(id) requested[#requested + 1] = id; return nil end,
            })
            put("GetItemInfo", nil)

            local fish = {}
            for _, m in ipairs{ "Data", "Tabs" } do
                local c = assert(loadfile("MehloFishing/" .. m .. ".lua"), m)
                c("MehloFishing", fish)
            end

            local got = fish.Tabs.Context().nameOf(6289)
            assert_eq(requested[1], 6289, "the uncached item was asked to load")
            assert_eq(got, nil, "what the load call returned is passed back")
        end)
    end,

    -- A cached name comes straight from the market cache: no load request is
    -- made and the cached string is handed back untouched.
    cached_name_is_returned_without_a_load = function(_, assert_eq)
        guarded(function()
            local requested = {}
            put("C_Item", {
                GetItemNameByID = function(id) return "Raw Longjaw Mud Snapper" end,
                GetItemInfo = function(id) requested[#requested + 1] = id; return nil end,
            })
            put("GetItemInfo", nil)

            local fish = {}
            for _, m in ipairs{ "Data", "Tabs" } do
                local c = assert(loadfile("MehloFishing/" .. m .. ".lua"), m)
                c("MehloFishing", fish)
            end

            local got = fish.Tabs.Context().nameOf(6289)
            assert_eq(got, "Raw Longjaw Mud Snapper", "the cached name is returned")
            assert_eq(#requested, 0, "a cached name triggers no load")
        end)
    end,
}
