-- Core's read-only accessor and the right-click hook, tested against a fake
-- client. Every global goes through put so it is restored.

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

-- Trimmed to what these tests read: recorded frames plus override writes.
local world = { created = {} }

-- Run one frame of the client timer queue: take the list, reset it, call each.
local function runTimers()
    local timers = world.timers
    world.timers = {}
    for _, fn in ipairs(timers) do fn() end
end

local function withClient(fn)
    world.created, world.overrides, world.spells, world.timers = {}, {}, {}, {}
    put("CreateFrame", function(kind, name, parent, template)
        local f = newFrame(kind, name, template)
        world.created[#world.created + 1] = f
        return f
    end)
    put("UIParent", newFrame("Frame", "UIParent"))
    put("WorldFrame", newFrame("Frame", "WorldFrame"))
    put("InCombatLockdown", function() return false end)
    put("GetCVar", function(n) return nil end)
    put("SetCVar", function() end)
    put("GetBindingKey", function(a) return nil end)
    put("SetOverrideBinding", function(frame, prio, key, a) world.overrides[#world.overrides+1] = { frame, prio, key, a } end)
    put("SetOverrideBindingSpell", function(frame, prio, key, s) world.spells[#world.spells+1] = { frame, prio, key, s } end)
    put("ClearOverrideBindings", function(frame) end)
    put("SetBinding", function() error("player binding touched") end)
    put("C_Timer", { After = function(sec, fn) world.timers[#world.timers + 1] = fn end })
    put("IsMouseButtonDown", function() return false end)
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

-- Logged-in as Player-1, no pole worn anywhere.
local function login(stubs)
    put("MehloFishingDB", {})
    put("UnitGUID", function() return "Player-1" end)
    put("UnitName", function() return "A","B" end)
    put("UnitClass", function() return nil,"W" end)
    put("UnitLevel", function() return 1 end)
    put("GetInventoryItemID", function() return nil end)
    for name, stub in pairs(stubs or {}) do put(name, stub) end
    local fish = loadAll()
    fish.Core.OnEvent("PLAYER_LOGIN")
    return fish
end

return {
    -- The accessor hands out a copy, never a live handle into the save.
    accessor_returns_a_fresh_copy = function(_, eq)
        withClient(function()
            local fish = login()
            fish.db.catches["Player-1"] = { Durotar = { [6291] = { count = 2, first = 1000, last = 1000 } } }
            local got = G.MehloFishing_GetCatches("Player-1")
            eq(got.Durotar[6291].count, 2); eq(got.Durotar[6291].first, 1000); eq(got.Durotar[6291].last, 1000)
            got.Durotar[6291].count = 99
            eq(G.MehloFishingDB.catches["Player-1"].Durotar[6291].count, 2, "save untouched")
            eq(next(G.MehloFishing_GetCatches("Nobody")), nil, "unknown guid empty")
            local mine = G.MehloFishing_GetCatches()
            eq(mine.Durotar[6291].count, 2, "no argument is the logged-in character")
            G.MehloFishing_GetCatches = nil
        end)
    end,

    -- Before PLAYER_LOGIN there is no db yet: an empty table, not an error.
    accessor_before_login_is_empty_not_an_error = function(_, eq)
        withClient(function()
            local fish = loadAll()
            eq(next(G.MehloFishing_GetCatches("Player-1")), nil, "empty before login")
            eq(fish.db, nil, "still no database")
        end)
    end,

    -- A left button never reaches Keys, so nothing may be overridden.
    click_hook_ignores_left_button = function(_, eq)
        withClient(function()
            login()
            G.WorldFrame.hooks.OnMouseUp(nil, "LeftButton")
            eq(#world.spells, 0, "no cast override"); eq(#world.overrides, 0, "no interact override")
        end)
    end,

    -- Something under the mouse stops the double click from arming at all.
    click_hook_right_button_over_a_unit_does_nothing = function(_, eq)
        withClient(function()
            login({ UnitExists = function() return true end })
            G.WorldFrame.hooks.OnMouseUp(nil, "RightButton")
            eq(#world.spells, 0, "no cast override"); eq(#world.overrides, 0, "no interact override")
        end)
    end,

    -- Positive control for the two tests above: they pass even when arming is
    -- broken because no pole is worn, which makes Keys.OnRightClickUp bail at
    -- the poleWorn check before it ever looks at the tooltip. With a pole worn
    -- (the 6256 returned by GetInventoryItemID("player", 16) is in Data.POLES),
    -- PLAYER_EQUIPMENT_CHANGED re-evaluates so the decision sees it, and the
    -- first right-click over open ground arms exactly one override: the Fishing
    -- spell bound to BUTTON2, recorded through SetOverrideBindingSpell in
    -- world.spells, with nothing on world.overrides. In a second client the same
    -- call over a shown GameTooltip arms nothing, total zero.
    click_hook_arms_on_open_ground_and_not_over_a_tooltip = function(_, eq)
        withClient(function()
            local fish = login({
                GetInventoryItemID = function() return 6256 end,
                UnitExists = function() return false end,
            })
            fish.Core.OnEvent("PLAYER_EQUIPMENT_CHANGED")
            put("GameTooltip", { IsShown = function() return false end })
            G.WorldFrame.hooks.OnMouseUp(nil, "RightButton")
            runTimers()
            eq(#world.spells, 1, "the double-click cast override is armed")
            eq(#world.overrides, 0, "no interact override")
        end)
        withClient(function()
            local fish = login({
                GetInventoryItemID = function() return 6256 end,
                UnitExists = function() return false end,
            })
            fish.Core.OnEvent("PLAYER_EQUIPMENT_CHANGED")
            put("GameTooltip", { IsShown = function() return true end })
            G.WorldFrame.hooks.OnMouseUp(nil, "RightButton")
            runTimers()
            eq(#world.spells + #world.overrides, 0, "a shown tooltip leaves nothing armed")
        end)
    end,

    -- With the right button still held down the deferred arm keeps waiting:
    -- neither timer frame may record anything, and only after the button goes
    -- up does the next frame arm exactly one cast override.
    click_hook_waits_while_the_right_button_is_down_and_never_arms_in_loot = function(_, eq)
        local buttonUp = false
        withClient(function()
            local fish = login({
                GetInventoryItemID = function() return 6256 end,
                UnitExists = function() return false end,
                IsMouseButtonDown = function() return not buttonUp end,
            })
            fish.Core.OnEvent("PLAYER_EQUIPMENT_CHANGED")
            put("GameTooltip", { IsShown = function() return false end })
            G.WorldFrame.hooks.OnMouseUp(nil, "RightButton")
            runTimers()
            runTimers()
            eq(#world.spells, 0, "nothing arms while the button is down")
            eq(#world.overrides, 0, "no interact override either")
            buttonUp = true
            runTimers()
            eq(#world.spells, 1, "the cast override arms once the button is up")
        end)
    end,

    -- The world tooltip is up for objects too: a shown GameTooltip with no unit
    -- under the cursor still counts as something there, so nothing is armed.
    click_hook_right_button_over_an_object_tooltip_does_nothing = function(_, eq)
        withClient(function()
            login({
                UnitExists = function() return false end,
                GameTooltip = { IsShown = function() return true end },
            })
            G.WorldFrame.hooks.OnMouseUp(nil, "RightButton")
            eq(#world.spells, 0, "no cast override"); eq(#world.overrides, 0, "no interact override")
        end)
    end,
}