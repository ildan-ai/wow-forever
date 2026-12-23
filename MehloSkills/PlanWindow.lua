local _, ns = ...

local PlanWindow = {}
ns.PlanWindow = PlanWindow

-- State and refresh logic for the Plan tab: when the plan is rebuilt,
-- when only the rows are remade, and how combat and item name waits are
-- handled. Everything the client offers is read at call time, so the
-- module loads and tests run without the game.

-- Milliseconds of work time. The profiler clock exists in the game;
-- tests and odd environments fall back to os.clock.
local function clock()
    if type(_G.debugprofilestop) == "function" then
        local ok, ms = pcall(_G.debugprofilestop)
        if ok and type(ms) == "number" then
            return ms
        end
        return 0
    end
    return os.clock() * 1000
end

-- The steps source the picks module wants: the market global when it is
-- a function, nil otherwise. Read at call time, never at load.
local function stepsFn()
    if type(_G.MehloMarket_LevelingStepsFor) == "function" then
        return _G.MehloMarket_LevelingStepsFor
    end
    return nil
end

-- Run one hook body behind a pcall, so an error in the body never
-- reaches the client's click handler.
local function hooked(body, ...)
    local ok, result = pcall(body, ...)
    if ok then
        return result
    end
    return nil
end

-- Refresh or, when combat blocks the draw, schedule the host's deferred
-- refresh so the tab comes back once combat ends.
local function refreshOrDefer(host)
    local result = PlanWindow.Refresh(host)
    if result == "combat" and type(host.state.onDeferred) == "function" then
        hooked(host.state.onDeferred)
    end
    return result
end

local function envOf(state)
    if type(state) ~= "table" or type(state.envFn) ~= "function" then
        return nil
    end
    local ok, env = pcall(state.envFn)
    if not ok then
        return nil
    end
    return env
end

-- The name for one item id. A cache miss asks the client to load the
-- data once per id and answers nil; the caller later redraws with
-- OnItemInfo when the names arrive.
local function nameFor(state, id)
    local item = _G.C_Item
    if type(item) ~= "table" or type(item.GetItemInfo) ~= "function" then
        return nil
    end
    local ok, name = pcall(item.GetItemInfo, id)
    if ok and type(name) == "string" and name ~= "" then
        return name
    end
    if type(state.requested) ~= "table" then
        state.requested = {}
    end
    if state.requested[id] then
        return nil
    end
    state.requested[id] = true
    if type(item.RequestLoadItemDataByID) == "function" then
        pcall(item.RequestLoadItemDataByID, id)
    end
    return nil
end

-- The icon for one item id, from the instant variant that never waits
-- on data. Anything but a number means no icon.
local function iconFor(id)
    local item = _G.C_Item
    if type(item) ~= "table" or type(item.GetItemInfoInstant) ~= "function" then
        return nil
    end
    local ok, _, _, _, _, icon = pcall(item.GetItemInfoInstant, id)
    if ok and type(icon) == "number" then
        return icon
    end
    return nil
end

-- One draw of the cached rows into a pane. Answers nil when the view
-- could not measure the content, the pane width when it could.
local function drawPane(state, pane, rows)
    local width = ns.PlanFrame.PaneWidth(pane) or 240
    local t0 = clock()
    local height = ns.PlanView.Draw(pane, rows, width)
    state.drawMs = state.drawMs + (clock() - t0)
    if type(height) ~= "number" then
        return nil
    end
    local child = pane.child
    if type(child) == "table" and type(child.SetSize) == "function" then
        local max = math.max(height, 10)
        pcall(child.SetSize, child, width, max)
    end
    return width
end

-- The plan must be rebuilt when the signature changed, the caller
-- forced it, or there is no cached model at all.
local function needsBuild(state, sig)
    if state.dirty == true or state.model == nil then
        return true
    end
    return sig ~= state.sig
end

-- The signature of everything the plan depends on, minus item names
-- and the minute of now, which only remake the rows.
local function signature(ctx)
    local parts = {}
    local add = function(value)
        parts[#parts + 1] = tostring(value)
    end
    add(ctx.levels)
    local picks = ns.PlanPicks.Active(ctx.settings, ctx.skills, ctx.loggedGuid, ctx.steps)
    for _, pick in ipairs(picks) do
        add(pick.guid .. "/" .. pick.profession .. "/" .. tostring(pick.goal) .. "/" .. tostring(ns.PlanPicks.SkillNow(ctx.skills, pick.guid, pick.profession)))
    end
    add(ctx.stock)
    add(ctx.steps)
    add(ctx.price)
    add(math.floor((ctx.now or 0) / 60))
    return table.concat(parts, "|")
end

local function refreshBody(host)
    local state = host.state
    if type(state) ~= "table" or type(state.envFn) ~= "function"
        or type(host.left) ~= "table" or type(host.right) ~= "table" then
        return "empty"
    end
    -- Combat forbids touching secured widgets, so the caller defers
    -- via OnDataEvent and the frame stays exactly as it was.
    if type(_G.InCombatLockdown) == "function" and _G.InCombatLockdown() then
        state.waiting = true
        return "combat"
    end
    state.waiting = false
    local env = state.envFn()
    if type(env) ~= "table" then
        env = {}
    end
    env.itemName = function(id)
        return nameFor(state, id)
    end
    env.itemIcon = function(id)
        return iconFor(id)
    end
    local ctx = ns.PlanModel.Context(env)
    -- goals are given before the signature is taken so the first draw and the next one agree
    if type(ns.PlanPicks) == "table" and type(ns.PlanPicks.Ensure) == "function" then
        pcall(ns.PlanPicks.Ensure, ctx.settings, ctx.skills, ctx.loggedGuid, ctx.steps)
    end
    local sig = signature(ctx)
    if needsBuild(state, sig) then
        local t0 = clock()
        local model = ns.PlanModel.Build(ctx)
        state.buildMs = clock() - t0
        state.model = model
        state.sig = sig
        state.dirty = false
    end
    -- Rows are always remade from the cached model: they depend on the
    -- selected character and on item names, which the signature does
    -- not cover on purpose.
    state.leftRows = ns.PlanLeft.Rows(state.model, ctx)
    state.rightRows = ns.PlanRight.Rows(state.model, ctx)
    -- RequestsUI may add buttons to the rows; it needs a refresh hook so
    -- its own actions can redraw the pane after acting.
    if type(ns.RequestsUI) == "table" and type(ns.RequestsUI.Decorate) == "function" then
        state.rightRows = ns.RequestsUI.Decorate(state.rightRows, state.model, ctx,
            function() refreshOrDefer(host) end)
    end
    state.ctx = ctx
    PlanWindow.Redraw(host)
    return "drawn"
end

local function redrawBody(host)
    local state = host.state
    if type(state) ~= "table" then
        return
    end
    if type(state.leftRows) ~= "table" or type(state.rightRows) ~= "table" then
        return
    end
    state.drawMs = 0
    drawPane(state, host.left, state.leftRows)
    drawPane(state, host.right, state.rightRows)
    -- Resetting the scroll position only makes sense once, right after
    -- the tab opened or the plan changed shape.
    if state.resetScroll == true then
        for _, pane in ipairs({ host.left, host.right }) do
            local scroll = pane.scroll
            if type(scroll) == "table" and type(scroll.SetVerticalScroll) == "function" then
                pcall(scroll.SetVerticalScroll, scroll, 0)
            end
        end
        state.resetScroll = false
    end
end

function PlanWindow.Create(parent, envFn, onDeferred)
    if type(ns.PlanFrame) ~= "table" or type(ns.PlanFrame.Create) ~= "function" then
        return nil
    end
    local host
    local hooks = {}
    hooks.getLevels = function()
        return hooked(function()
            local env = envFn and envFn() or nil
            local settings = env and env.settings or nil
            return ns.PlanPicks.Levels(settings)
        end)
    end
    hooks.onLevels = function(n)
        hooked(function()
            local env = envFn and envFn() or nil
            local settings = env and env.settings or nil
            if ns.PlanPicks.SetLevels(settings, n, env and env.skills, env and env.loggedGuid,
                stepsFn()) then
                PlanWindow.Invalidate(host)
                host.state.resetScroll = true
                refreshOrDefer(host)
            end
        end)
    end
    hooks.onToggle = function(guid, profession, checked)
        hooked(function()
            local env = envFn and envFn() or nil
            local settings = env and env.settings or nil
            if ns.PlanPicks.Set(settings, env and env.skills, env and env.loggedGuid,
                stepsFn(), guid, profession, checked == true) then
                PlanWindow.Invalidate(host)
                host.state.resetScroll = true
            end
            -- Refresh runs even when nothing changed, so the check box
            -- snaps back to the saved state instead of the clicked one.
            refreshOrDefer(host)
        end)
    end
    host = ns.PlanFrame.Create(parent, hooks)
    if host == nil then
        return nil
    end
    host.state = host.state or {}
    host.state.envFn = envFn
    host.state.onDeferred = onDeferred
    host.state.requested = {}
    host.onSize = function()
        hooked(function()
            PlanWindow.Redraw(host)
        end)
    end
    return host
end

function PlanWindow.Invalidate(host)
    if type(host) == "table" and type(host.state) == "table" then
        host.state.dirty = true
    end
end

function PlanWindow.Open(host)
    if type(host) ~= "table" then
        return nil
    end
    PlanWindow.Invalidate(host)
    if type(host.state) == "table" then
        host.state.resetScroll = true
    end
    ns.PlanFrame.Show(host)
    ns.PlanFrame.SyncLevels(host)
    return PlanWindow.Refresh(host)
end

function PlanWindow.Close(host)
    if type(host) ~= "table" then
        return
    end
    ns.PlanView.Hide(host.left)
    ns.PlanView.Hide(host.right)
    ns.PlanFrame.Hide(host)
end

function PlanWindow.Refresh(host)
    if type(host) ~= "table" then
        return "empty"
    end
    local ok, result = pcall(refreshBody, host)
    if ok and type(result) == "string" then
        return result
    end
    -- Any error in the refresh path leaves the tab blank rather than
    -- throwing into the caller's event handler.
    return "empty"
end

function PlanWindow.Redraw(host)
    if type(host) ~= "table" then
        return
    end
    pcall(redrawBody, host)
end

function PlanWindow.OnItemInfo(host)
    if type(host) ~= "table" or type(host.state) ~= "table" then
        return "ignored"
    end
    local state = host.state
    -- Already waiting on one: the pending timer refreshes with the
    -- newest names, so no second timer is queued.
    if state.itemQueued == true then
        return "scheduled"
    end
    state.itemQueued = true
    local timer = _G.C_Timer
    if type(timer) == "table" and type(timer.After) == "function" then
        timer.After(0.2, function()
            state.itemQueued = false
            refreshOrDefer(host)
        end)
        return "scheduled"
    end
    -- No timer api (tests, odd environments): redraw right away.
    state.itemQueued = false
    refreshOrDefer(host)
    return "now"
end

function PlanWindow.Timing(host)
    local out = { buildMs = 0, drawMs = 0 }
    if type(host) ~= "table" or type(host.state) ~= "table" then
        return out
    end
    local state = host.state
    if type(state.buildMs) == "number" then
        out.buildMs = state.buildMs
    end
    if type(state.drawMs) == "number" then
        out.drawMs = state.drawMs
    end
    return out
end

return PlanWindow
