-- Fake client for Core.lua tests: recording frames, event-driven stubs.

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
    put("time", function() return 1000 end)
    local ok, err = pcall(fn)
    for n, r in pairs(saved) do if r.has then G[n] = r.old else G[n] = nil end end
    if not ok then error(err) end
end

local function loadAll()
    local fish = {}
    for _, m in ipairs{ "Data", "Pick", "Catches", "Cvars", "Keys", "Env", "Core" } do
        local c = assert(loadfile("MehloFishing/" .. m .. ".lua"), m)
        c("MehloFishing", fish)
    end
    return fish
end

return {
    core_login_creates_db_and_restores_a_changed_session = function(_, eq)
        withClient(function()
            put("MehloFishingDB", { restore = { SoftTargetInteract = "1" } })
            world.cvars.SoftTargetInteract = "3"
            put("UnitGUID", function() return "Player-1" end)
            put("UnitName", function() return "Oc", "Mehl" end)
            put("UnitClass", function() return nil, "Hunter" end)
            put("UnitLevel", function() return 7 end)
            put("GetInventoryItemID", function() return nil end)
            local fish = loadAll()
            fish.Core.OnEvent("PLAYER_LOGIN")
            eq(fish.db, G.MehloFishingDB, "db reused")
            eq(world.cvars.SoftTargetInteract, "1", "cvar restored")
            eq(G.MehloFishingDB.restore, nil, "restore cleared")
            local rec = G.MehloFishingDB.characters["Player-1"]
            eq(rec.name, "Oc"); eq(rec.surname, "Mehl"); eq(rec.level, 7); eq(rec.class, "Hunter")
            local reg = {}
            for _, fr in ipairs(world.created) do if rawget(fr, "name") == nil then for _, c in ipairs(fr.calls) do if c[1]=="RegisterEvent" then reg[c[2]]=true end end end end
            eq(reg.PLAYER_LOGIN, true); eq(reg.LOOT_OPENED, true)
            -- The death and ghost events feed Evaluate too: while dead or a
            -- ghost the machine must put the originals back and re-run once the
            -- player is alive again.
            eq(reg.PLAYER_DEAD, true)
            eq(reg.PLAYER_ALIVE, true)
            eq(reg.PLAYER_UNGHOST, true)
        end)
    end,

    core_records_loot_once_per_window = function(_, eq)
        withClient(function()
            put("MehloFishingDB", {})
            put("UnitGUID", function() return "Player-1" end)
            put("UnitName", function() return "A","B" end)
            put("UnitClass", function() return nil,"W" end)
            put("UnitLevel", function() return 1 end)
            put("IsFishingLoot", function() return true end)
            put("GetNumLootItems", function() return 1 end)
            put("LootSlotHasItem", function() return true end)
            put("GetLootSlotLink", function() return "item:6291" end)
            put("GetLootSlotInfo", function() return "i","n",2 end)
            put("GetRealZoneText", function() return "Durotar" end)
            local fish = loadAll()
            fish.Core.OnEvent("PLAYER_LOGIN")
            fish.Core.OnEvent("LOOT_OPENED"); fish.Core.OnEvent("LOOT_OPENED")
            eq(G.MehloFishingDB.catches["Player-1"].Durotar[6291].count, 2, "once per window")
            eq(fish.Keys.GetView().trip, 2)
            fish.Core.OnEvent("LOOT_CLOSED"); fish.Core.OnEvent("LOOT_OPENED")
            eq(G.MehloFishingDB.catches["Player-1"].Durotar[6291].count, 4, "new window counts again")
        end)
    end,

    core_ignores_loot_that_is_not_fishing = function(_, eq)
        withClient(function()
            put("MehloFishingDB", {})
            put("UnitGUID", function() return "Player-1" end)
            put("UnitName", function() return "A","B" end)
            put("UnitClass", function() return nil,"W" end)
            put("UnitLevel", function() return 1 end)
            put("IsFishingLoot", function() return false end)
            put("GetNumLootItems", function() return 1 end)
            put("LootSlotHasItem", function() return true end)
            put("GetLootSlotLink", function() return "item:6291" end)
            put("GetRealZoneText", function() return "Durotar" end)
            local fish = loadAll()
            fish.Core.OnEvent("PLAYER_LOGIN")
            fish.Core.OnEvent("LOOT_OPENED")
            eq(next(G.MehloFishingDB.catches["Player-1"] or {}), nil, "nothing recorded for player")
            eq(fish.Keys.GetView().trip, 0)
        end)
    end,

    core_combat_start_repaints_the_window = function(_, eq)
        withClient(function()
            put("MehloFishingDB", {})
            put("UnitGUID", function() return "Player-1" end)
            put("UnitName", function() return "A","B" end)
            put("UnitClass", function() return nil,"W" end)
            put("UnitLevel", function() return 1 end)
            put("IsFishingLoot", function() return true end)
            put("GetNumLootItems", function() return 1 end)
            put("LootSlotHasItem", function() return true end)
            put("GetLootSlotLink", function() return "item:6291" end)
            put("GetLootSlotInfo", function() return "i","n",2 end)
            put("GetRealZoneText", function() return "Durotar" end)
            local fish = loadAll()
            fish.Core.OnEvent("PLAYER_LOGIN")
            local calls = 0
            fish.Bar = { Refresh = function() calls = calls + 1 end }
            fish.Core.OnEvent("PLAYER_REGEN_DISABLED")
            eq(calls, 1, "Bar.Refresh called once on combat start")
        end)
    end,

    core_combat_end_repaints_the_window = function(_, eq)
        withClient(function()
            put("MehloFishingDB", {})
            put("UnitGUID", function() return "Player-1" end)
            put("UnitName", function() return "A","B" end)
            put("UnitClass", function() return nil,"W" end)
            put("UnitLevel", function() return 1 end)
            put("IsFishingLoot", function() return true end)
            put("GetNumLootItems", function() return 1 end)
            put("LootSlotHasItem", function() return true end)
            put("GetLootSlotLink", function() return "item:6291" end)
            put("GetLootSlotInfo", function() return "i","n",2 end)
            put("GetRealZoneText", function() return "Durotar" end)
            local fish = loadAll()
            fish.Core.OnEvent("PLAYER_LOGIN")
            local calls = 0
            fish.Bar = { Refresh = function() calls = calls + 1 end }
            fish.Core.OnEvent("PLAYER_REGEN_ENABLED")
            eq(calls >= 1, true, "Bar.Refresh called at least once on combat end")
        end)
    end,
}