-- Wiring tests: Core.lua and UI.lua against ns.Session. The setup follows
-- mehlofishing_core_test.lua (put/restore for every _G field touched, frames
-- recorded), loads Data, Catches, Session, Cvars, Keys, Env, Core, UI into one
-- namespace, and stubs the bar the way mehlofishing_ui_test.lua does.

local G = _G
local saved = {}
local function put(name, value)
    if saved[name] == nil then saved[name] = { has = G[name] ~= nil, old = G[name] } end
    G[name] = value
end

local function newFrame(kind, name, template)
    local f = { calls = {}, scripts = {}, attrs = {}, hooks = {}, kind = kind, name = name, template = template }
    setmetatable(f, { __index = function(t, method)
        return function(_, ...) t.calls[#t.calls + 1] = { method, ... }; return nil end
    end })
    function f:SetScript(scriptName, handler) self.scripts[scriptName] = handler; self.calls[#self.calls+1] = { "SetScript", scriptName, handler } end
    function f:SetAttribute(attrName, v) self.attrs[attrName] = v; self.calls[#self.calls+1] = { "SetAttribute", attrName, v } end
    function f:HookScript(scriptName, handler) self.hooks[scriptName] = handler; self.calls[#self.calls+1] = { "HookScript", scriptName, handler } end
    return f
end

local world = { cvars = {}, sets = {}, created = {}, bindings = {}, timers = {} }

local function withClient(fn)
    world.cvars, world.sets, world.created, world.bindings = {}, {}, {}, {}
    world.timers, world.overrides, world.spells, world.clears, world.stateDrivers = {}, {}, {}, nil, nil
    put("CreateFrame", function(kind, name, parent, template)
        local f = newFrame(kind, name, template)
        world.created[#world.created + 1] = f
        return f
    end)
    put("UIParent", newFrame("Frame", "UIParent"))
    put("WorldFrame", newFrame("Frame", "WorldFrame"))
    put("RegisterStateDriver", function(frame, state, rule) world.stateDrivers = world.stateDrivers or {}; world.stateDrivers[#world.stateDrivers+1] = { frame, state, rule } end)
    put("InCombatLockdown", function() return false end)
    put("GetCVar", function(n) return world.cvars[n] end)
    put("SetCVar", function(n, v) world.sets[#world.sets+1] = { n, v }; world.cvars[n] = v end)
    put("GetBindingKey", function(a) return world.bindings[a] end)
    put("SetOverrideBinding", function(frame, prio, key, a) world.overrides = world.overrides or {}; world.overrides[#world.overrides+1] = { frame, prio, key, a } end)
    put("SetOverrideBindingSpell", function(frame, prio, key, s) world.spells = world.spells or {}; world.spells[#world.spells+1] = { frame, prio, key, s } end)
    put("ClearOverrideBindings", function(frame) world.clears = (world.clears or 0) + 1 end)
    put("SetBinding", function() error("player binding touched") end)
    put("C_Timer", { After = function(sec, fn) world.timers[#world.timers+1] = { sec, fn } end })
    put("UnitGUID", function() return "Player-1" end)
    put("UnitName", function() return "Oc", "Mehl" end)
    put("UnitClass", function() return nil, "Hunter" end)
    put("UnitLevel", function() return 7 end)
    put("GetInventoryItemID", function() return nil end)
    local ok, err = pcall(fn)
    for n, r in pairs(saved) do if r.has then G[n] = r.old else G[n] = nil end end
    if not ok then error(err) end
end

local function loadAll()
    local fish = {}
    for _, m in ipairs{ "Data", "Pick", "Catches", "Session", "Cvars", "Keys", "Env", "Core", "UI" } do
        local c = assert(loadfile("MehloFishing/" .. m .. ".lua"), m)
        c("MehloFishing", fish)
    end
    return fish
end

-- The bar stub from mehlofishing_ui_test.lua: every call pushes its name onto
-- the log and IsShown reads the mutable "shown".
local function stubBar(ns)
    local state = { log = {}, shown = false }
    local function record(name)
        return function() state.log[#state.log + 1] = name end
    end
    ns.Bar = {
        Show = record("Show"), Hide = record("Hide"),
        Refresh = record("Refresh"), Toggle = record("Toggle"),
        IsShown = function() return state.shown end,
    }
    return state
end

return {
    -- PLAYER_LOGIN stamps db.installed with time() when the save carries no
    -- number, and keeps the number an existing save already has.
    login_stamps_installed_once = function(_, eq)
        withClient(function()
            local now = 1234
            put("time", function() return now end)
            put("MehloFishingDB", {})
            local fish = loadAll()
            stubBar(fish)
            fish.Core.OnEvent("PLAYER_LOGIN")
            eq(G.MehloFishingDB.installed, 1234, "stamped when missing")
            -- The second login keeps the existing number instead of restamping.
            now = 9999
            fish.Core.OnEvent("PLAYER_LOGIN")
            eq(G.MehloFishingDB.installed, 1234, "existing number kept")
        end)
    end,

    -- Catches.CountSession runs once per session per zone: two loots in one
    -- zone in one session give it 1, a loot in another zone gives that zone 1,
    -- and one second past SESSION_IDLE_SECONDS a new loot in the first zone
    -- opens a second session there, so it reaches 2.
    loot_counts_one_saved_session_per_session_and_zone = function(_, eq)
        withClient(function()
            local now = 1000
            local idle = 1800 -- Data.SESSION_IDLE_SECONDS
            put("time", function() return now end)
            put("GetRealZoneText", function() return "Durotar" end)
            put("IsFishingLoot", function() return true end)
            put("GetNumLootItems", function() return 1 end)
            put("LootSlotHasItem", function() return true end)
            put("GetLootSlotLink", function() return "item:6291" end)
            put("GetLootSlotInfo", function() return "i", "n", 1 end)
            put("MehloFishingDB", {})
            local fish = loadAll()
            stubBar(fish)
            fish.Core.OnEvent("PLAYER_LOGIN")
            local db = fish.db
            local function counted(zone)
                local byGuid = db.sessions["Player-1"]
                return byGuid and byGuid[zone]
            end
            -- First loot window in Durotar: one session for the zone.
            fish.Core.OnEvent("LOOT_OPENED"); fish.Core.OnEvent("LOOT_CLOSED")
            eq(counted("Durotar"), 1, "one session per session")
            -- Second loot window in the same zone, same session: still one.
            fish.Core.OnEvent("LOOT_OPENED"); fish.Core.OnEvent("LOOT_CLOSED")
            eq(counted("Durotar"), 1, "same session counts once")
            -- Another zone: its first session.
            G.GetRealZoneText = function() return "The Barrens" end
            now = now + 60
            fish.Core.OnEvent("LOOT_OPENED"); fish.Core.OnEvent("LOOT_CLOSED")
            eq(counted("The Barrens"), 1, "new zone gets its session")
            -- Past the idle window back in Durotar: a fresh session there.
            G.GetRealZoneText = function() return "Durotar" end
            now = now + idle + 1
            fish.Core.OnEvent("LOOT_OPENED"); fish.Core.OnEvent("LOOT_CLOSED")
            eq(counted("Durotar"), 2, "idle ends the session, next loot counts again")
        end)
    end,

    -- The pole going on after it was off opens the session (PoleOn once,
    -- Snapshot shows poleOnKnown true), while a fresh namespace whose first
    -- OnView already has the pole worn never opened one (Snapshot stays nil).
    pole_on_after_off_starts_session_but_first_pass_does_not = function(_, eq)
        withClient(function()
            local now = 2000
            put("time", function() return now end)
            put("GetRealZoneText", function() return "Durotar" end)
            put("MehloFishingDB", {})
            local fish = loadAll()
            local bar = stubBar(fish)
            fish.db = fish.Data.EnsureDB({})
            -- First pass: the pole is already worn (wasWorn nil), no session.
            fish.UI.OnView({ poleWorn = true })
            eq(fish.Session.Snapshot("Durotar", now), nil, "first pass opens no session")
            -- Pole off, then on again: the false -> true transition runs PoleOn.
            fish.UI.OnView({ poleWorn = false })
            now = now + 10
            fish.UI.OnView({ poleWorn = true })
            local snap = fish.Session.Snapshot("Durotar", now)
            eq(snap ~= nil, true, "PoleOn ran once")
            eq(snap.poleOnKnown, true)
            eq(snap.startedAt, now)
            eq(snap.zone, "Durotar")
            -- The transition only: another worn pass changes no session.
            local started = now
            now = now + 5
            fish.UI.OnView({ poleWorn = true })
            eq(fish.Session.Snapshot("Durotar", now).startedAt, started)
            -- And the bar only showed on the transitions.
            eq(bar.log[1], "Show")
        end)
    end,

    -- A zone change ends the session for good: the session opened in Durotar
    -- is dropped by the ZONE_CHANGED_NEW_AREA event while the player is in
    -- Orgrimmar, so coming back cannot revive it even though the idle window
    -- never passed in between.
    zone_change_event_ends_the_session = function(_, eq)
        withClient(function()
            local now = 1000
            put("time", function() return now end)
            put("GetRealZoneText", function() return "Durotar" end)
            put("MehloFishingDB", {})
            local fish = loadAll()
            local bar = stubBar(fish)
            fish.Core.OnEvent("PLAYER_LOGIN")
            fish.Session.PoleOn("Durotar", 1000)
            eq(fish.Session.Snapshot("Durotar", 1000) ~= nil, true, "session running")
            -- Leaving for another zone fires the event while the new zone is
            -- already in effect.
            G.GetRealZoneText = function() return "Orgrimmar" end
            now = 1100
            local before = #bar.log
            fish.Core.OnEvent("ZONE_CHANGED_NEW_AREA")
            local after = #bar.log
            -- The zone change must repaint the bar so it stops showing the old
            -- zone's fish.
            eq(after > before, true, "bar Refresh was called on zone change")
            -- Back in the old zone: the session stays dropped, because the
            -- idle window never passed in between.
            G.GetRealZoneText = function() return "Durotar" end
            now = 1200
            eq(fish.Session.Snapshot("Durotar", 1200), nil, "zone change ends the session for good")
        end)
    end,
}