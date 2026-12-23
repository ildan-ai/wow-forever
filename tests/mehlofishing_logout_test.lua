-- Fake client for the logout restore tests: cvars can refuse, ignore or
-- reformat writes so pending restores survive a session boundary.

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

local ORIGINAL = { SoftTargetInteract = "1", Sound_SFXVolume = "0.5", Sound_MusicVolume = "0.4", Sound_AmbienceVolume = "0.6" }
local world = { cvars = {}, sets = {}, created = {}, raise = {}, ignore = {} }

local function withClient(fn)
    world.cvars = {
        SoftTargetInteract = ORIGINAL.SoftTargetInteract,
        Sound_SFXVolume = ORIGINAL.Sound_SFXVolume,
        Sound_MusicVolume = ORIGINAL.Sound_MusicVolume,
        Sound_AmbienceVolume = ORIGINAL.Sound_AmbienceVolume,
    }
    world.sets, world.created = {}, {}
    world.raise, world.ignore = {}, {}
    world.normalize, world.combat, world.channeling, world.equipped = false, false, false, nil
    put("CreateFrame", function(kind, name, parent, template)
        local f = newFrame(kind, name, template)
        world.created[#world.created + 1] = f
        return f
    end)
    put("UIParent", newFrame("Frame", "UIParent"))
    put("WorldFrame", newFrame("Frame", "WorldFrame"))
    put("InCombatLockdown", function() return world.combat == true end)
    put("GetCVar", function(n) return world.cvars[n] end)
    put("SetCVar", function(n, v)
        world.sets[#world.sets + 1] = { n, v }
        if world.raise[n] then error("refused") elseif world.ignore[n] then
            return
        elseif world.normalize and v == "1.0" then
            world.cvars[n] = "1"
        else
            world.cvars[n] = v
        end
    end)
    put("GetInventoryItemID", function() return world.equipped end)
    put("UnitChannelInfo", function() if world.channeling then return "Fishing" end; return nil end)
    put("UnitExists", function() return false end)
    put("UnitName", function() return "A", "B" end)
    put("UnitGUID", function() return "Player-1" end)
    put("UnitClass", function() return nil, "W" end)
    put("UnitLevel", function() return 1 end)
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

local function start(savedDB)
    put("MehloFishingDB", savedDB or {})
    local fish = loadAll()
    fish.Core.OnEvent("PLAYER_LOGIN")
    return fish
end

local function assertOriginals(eq)
    for n, v in pairs(ORIGINAL) do eq(world.cvars[n], v, n .. " put back") end
end

return {
    soft_target_is_raised_only_while_a_bobber_is_out = function(_, eq)
        withClient(function()
            world.equipped = 6256
            local fish = start()
            eq(world.cvars.SoftTargetInteract, "1", "pole worn, no bobber out")
            world.channeling = true
            fish.Core.OnEvent("UNIT_SPELLCAST_CHANNEL_START")
            eq(world.cvars.SoftTargetInteract, "3", "bobber out raises soft target")
            world.channeling = false
            fish.Core.OnEvent("UNIT_SPELLCAST_CHANNEL_STOP")
            eq(world.cvars.SoftTargetInteract, "1", "bobber gone lowers soft target")
        end)
    end,

    login_with_the_pole_worn_never_raises_soft_target = function(_, eq)
        withClient(function()
            world.equipped = 6256
            local fish = start()
            fish.Core.OnEvent("PLAYER_ENTERING_WORLD")
            fish.Core.OnEvent("BAG_UPDATE_DELAYED")
            fish.Core.OnEvent("PLAYER_EQUIPMENT_CHANGED")
            fish.Core.OnEvent("UPDATE_BINDINGS")
            for _, entry in ipairs(world.sets) do
                if entry[1] == "SoftTargetInteract" then
                    eq(tonumber(entry[2]) <= 1, true, "SoftTargetInteract raised during login")
                end
            end
            eq(world.cvars.SoftTargetInteract, "1", "login leaves soft target alone")
        end)
    end,

    logout_event_is_registered = function(_, eq)
        withClient(function()
            local fish = start()
            local reg = {}
            for _, fr in ipairs(world.created) do
                for _, c in ipairs(fr.calls) do
                    if c[1] == "RegisterEvent" then reg[c[2]] = true end
                end
            end
            eq(reg.PLAYER_LOGOUT, true, "logout handled")
            eq(fish ~= nil, true, "addon loaded")
        end)
    end,

    logout_with_the_pole_worn_puts_every_setting_back = function(_, eq)
        withClient(function()
            world.equipped = 6256
            local fish = start()
            eq(world.cvars.Sound_MusicVolume, "0", "splash volumes apply while the pole is worn")
            fish.Core.OnEvent("PLAYER_LOGOUT")
            assertOriginals(eq)
            eq(fish.db.restore, nil, "restore cleared after logout")
        end)
    end,

    logout_while_channeling_puts_every_setting_back = function(_, eq)
        withClient(function()
            world.equipped = 6256
            world.channeling = true
            local fish = start()
            fish.Core.OnEvent("UNIT_SPELLCAST_CHANNEL_START")
            fish.Core.OnEvent("PLAYER_LOGOUT")
            assertOriginals(eq)
            eq(fish.db.restore, nil, "restore cleared after logout")
        end)
    end,

    nothing_raises_the_settings_again_after_logout = function(_, eq)
        withClient(function()
            world.equipped = 6256
            local fish = start()
            fish.Core.OnEvent("PLAYER_LOGOUT")
            world.channeling = true
            fish.Core.OnEvent("UNIT_SPELLCAST_CHANNEL_START")
            fish.Core.OnEvent("PLAYER_EQUIPMENT_CHANGED")
            fish.Core.OnEvent("BAG_UPDATE_DELAYED")
            fish.Core.OnEvent("PLAYER_REGEN_ENABLED")
            assertOriginals(eq)
            eq(fish.db.restore, nil, "restore stays cleared after logout")
        end)
    end,

    refused_writes_at_logout_in_combat_are_kept_for_the_next_login = function(_, eq)
        withClient(function()
            world.equipped = 6256
            world.channeling = true
            local fish = start()
            fish.Core.OnEvent("UNIT_SPELLCAST_CHANNEL_START")
            world.combat = true
            world.raise.SoftTargetInteract = true
            world.ignore.Sound_MusicVolume = true
            local ok = pcall(fish.Core.OnEvent, "PLAYER_LOGOUT")
            eq(ok, true, "logout must not raise")
            eq(world.cvars.Sound_SFXVolume, "0.5", "sfx restored")
            eq(world.cvars.Sound_AmbienceVolume, "0.6", "ambience restored")
            eq(type(fish.db.restore), "table", "pending restore kept")
            eq(fish.db.restore.SoftTargetInteract, "1", "soft target pending")
            eq(fish.db.restore.Sound_MusicVolume, "0.4", "music pending")
            eq(fish.db.restore.Sound_SFXVolume, nil, "sfx not pending")
            eq(fish.db.restore.Sound_AmbienceVolume, nil, "ambience not pending")
            local db = fish.db
            world.combat = false
            world.raise = {}
            world.ignore = {}
            world.equipped = nil
            world.channeling = false
            local nextFish = start(db)
            assertOriginals(eq)
            eq(nextFish.db.restore, nil, "restore cleared on next login")
        end)
    end,

    a_refused_restore_when_the_pole_comes_off_keeps_its_entry = function(_, eq)
        withClient(function()
            world.equipped = 6256
            local fish = start()
            world.ignore.Sound_MusicVolume = true
            world.equipped = nil
            fish.Core.OnEvent("PLAYER_EQUIPMENT_CHANGED")
            eq(type(fish.db.restore), "table", "refused restore kept")
            eq(fish.db.restore.Sound_MusicVolume, "0.4", "music kept pending")
            world.ignore = {}
            fish.Core.OnEvent("PLAYER_EQUIPMENT_CHANGED")
            eq(world.cvars.Sound_MusicVolume, "0.4", "music restored on retry")
            eq(fish.db.restore, nil, "restore cleared after retry")
        end)
    end,

    a_value_the_game_reformats_does_not_keep_its_entry = function(_, eq)
        withClient(function()
            world.normalize = true
            world.cvars.Sound_SFXVolume = "0"
            local fish = start({ restore = { Sound_SFXVolume = "1.0" } })
            eq(world.cvars.Sound_SFXVolume, "1", "reformatted value applied")
            eq(fish.db.restore, nil, "restore cleared anyway")
        end)
    end,

    a_saved_entry_that_is_not_a_string_is_dropped = function(_, eq)
        withClient(function()
            local fish = start({ restore = { SoftTargetInteract = 1 } })
            eq(fish.db.restore, nil, "non string entry dropped")
            eq(#world.sets, 0, "nothing written for a bad entry")
        end)
    end,
}
