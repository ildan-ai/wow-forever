local _, ns = ...

local Core = {}

Core.REDRAW_DELAY = 0.2
-- Many item names can arrive together, so they share one redraw.
Core.redrawQueued = false

-- Wiring between the game and the machine in Keys.lua: one event frame that
-- feeds every state change into Keys.Evaluate, the loot window turned into a
-- trip of catches, and the read-only accessor other Mehlo addons use to peek at
-- the saved catches. Only _G.CreateFrame is called while this file loads (via
-- ns.Env.CreateFrames), so loading it under plain LuaJIT touches no client API;
-- everything else runs from event handlers. ns.Settings and ns.UI load after
-- this file, so both are checked for nil before use.

-- Name shown on the binding header and the key press itself. The key is bound
-- straight to the addon's secure button in Bindings.xml, so the game itself
-- runs the equip or cast; no Lua function runs from the binding.
_G.BINDING_HEADER_MEHLOFISHING = "Mehlo Fishing"
_G["BINDING_NAME_CLICK MehloFishingKey:LeftButton"] = "Fish key: equip the pole, cast, loot the bobber"

-- The frames the one key works through: the key button that carries the macro
-- for one press, the lure button that applies the enchant and casts and the
-- equip button that wears the pole (UI reparents both once it builds), and the
-- owner frame that holds the override bindings.
Core.frames = ns.Env.CreateFrames()
Core.env = ns.Env.Build(Core.frames)
Core.lureButton = Core.frames.lureButton
Core.equipButton = Core.frames.equipButton

if type(_G.CreateFrame) == "function" then
    local frame = _G.CreateFrame("Frame")
    Core.eventFrame = frame

    -- Every event the addon reacts to. Each registration is wrapped in a pcall
    -- because a client may lack one of these events entirely; a missing
    -- registration must not stop the rest.
    local names = {
        "PLAYER_LOGIN",
        "PLAYER_LOGOUT",
        "PLAYER_ENTERING_WORLD",
        "PLAYER_LEAVING_WORLD",
        "BAG_UPDATE_DELAYED",
        "PLAYER_EQUIPMENT_CHANGED",
        "UNIT_SPELLCAST_CHANNEL_START",
        "UNIT_SPELLCAST_CHANNEL_STOP",
        "PLAYER_SOFT_INTERACT_CHANGED",
        "UPDATE_BINDINGS",
        "PLAYER_REGEN_DISABLED",
        "PLAYER_REGEN_ENABLED",
        -- A dead player or a ghost must not keep the fishing settings changed,
        -- so death and release re-run the decision.
        "PLAYER_DEAD",
        "PLAYER_ALIVE",
        "PLAYER_UNGHOST",
        "UNIT_INVENTORY_CHANGED",
        "GET_ITEM_INFO_RECEIVED",
        "LOOT_OPENED",
        "LOOT_CLOSED",
        "PLAYER_LEVEL_UP",
        "ZONE_CHANGED_NEW_AREA",
    }
    -- The unit-scoped events are registered for the player only: another
    -- unit's event can carry a hidden token, and comparing it errors.
    local unitScoped = {
        UNIT_SPELLCAST_CHANNEL_START = true,
        UNIT_SPELLCAST_CHANNEL_STOP = true,
        UNIT_INVENTORY_CHANGED = true,
    }
    for index = 1, #names do
        local name = names[index]
        if unitScoped[name] then
            pcall(frame.RegisterUnitEvent, frame, name, "player")
        else
            pcall(frame.RegisterEvent, frame, name)
        end
    end

    frame:SetScript("OnEvent", function(_, event, ...)
        Core.OnEvent(event, ...)
    end)
end

-- The per-character identifier of the player, or nil when the client has no
-- UnitGUID. Catches keys its whole log by this value, so a nil here simply
-- means nothing can be remembered yet.
function Core.PlayerGUID()
    if type(_G.UnitGUID) ~= "function" then
        return nil
    end
    return _G.UnitGUID("player")
end

-- The zone name of the player right now, or nil when the client has no
-- GetRealZoneText, answers nothing, or answers an empty string. Every place
-- that needs a zone goes through here, so one change covers all of them.
function Core.CurrentZone()
    if type(_G.GetRealZoneText) ~= "function" then
        return nil
    end
    local text = _G.GetRealZoneText()
    if type(text) == "string" and text ~= "" then
        return text
    end
    return nil
end

-- Write who is playing right now into the saved database: name, surname, level
-- and class, keyed by the GUID. Every client call is guarded with a type test,
-- since any of these reads may be missing, and a record is only written when
-- the database and a GUID exist. Runs on login and again on level up, which is
-- what keeps the saved level honest.
function Core.RememberCharacter()
    if ns.db == nil then
        return
    end
    local guid = Core.PlayerGUID()
    if guid == nil then
        return
    end
    local name, surname = nil, nil
    if type(_G.UnitName) == "function" then
        name, surname = _G.UnitName("player")
    end
    local _, class = nil, nil
    if type(_G.UnitClass) == "function" then
        _, class = _G.UnitClass("player")
    end
    local level = nil
    if type(_G.UnitLevel) == "function" then
        level = _G.UnitLevel("player")
    end
    ns.Catches.SetCharacter(ns.db, guid, name, surname, level, class)
end

-- A table shaped like the loot window API, each field taken straight from the
-- client when it exists and left nil otherwise. Data.ParseLoot checks each
-- field with a type test, so a client missing part of the API simply yields
-- fewer entries instead of an error.
function Core.LootApi()
    return {
        IsFishingLoot = _G.IsFishingLoot,
        GetNumLootItems = _G.GetNumLootItems,
        LootSlotHasItem = _G.LootSlotHasItem,
        GetLootSlotLink = _G.GetLootSlotLink,
        GetLootSlotInfo = _G.GetLootSlotInfo,
    }
end

-- Turn the open loot window into a trip: every entry of the parse becomes one
-- Record on the saved log plus a matching count toward the "this trip" count
-- shown on the bar. Why the flag: a loot window opens once but LOOT_OPENED
-- can repeat while the same window stays open, so a window is counted once and
-- the flag is cleared on LOOT_CLOSED, letting the next window count again.
function Core.RecordLoot()
    if ns.db == nil then
        return
    end
    local guid = Core.PlayerGUID()
    if guid == nil then
        return
    end
    if Core.lootRecorded == true then
        return
    end
    Core.lootRecorded = true

    local zone = Core.CurrentZone()
    if zone == nil then
        return
    end

    local now = _G.time()
    local entries = ns.Data.ParseLoot(Core.LootApi())
    for index = 1, #entries do
        local entry = entries[index]
        ns.Catches.Record(ns.db, guid, zone, entry.itemID, entry.count, now)
        -- The memory session is counted once per zone per session: Add answers
        -- true on the first catch of a session, which is when CountSession runs.
        if ns.Session ~= nil then
            if ns.Session.Add(zone, entry.itemID, entry.count, now) == true then
                ns.Catches.CountSession(ns.db, guid, zone)
            end
        end
        ns.Keys.AddTrip(entry.count)
    end

    if ns.UI ~= nil and type(ns.UI.RefreshCatches) == "function" then
        ns.UI.RefreshCatches()
    end
end

-- One redraw of the window for any number of item names that arrive within REDRAW_DELAY. Without a client timer it redraws at once.
function Core.QueueRedraw()
    local function redraw()
        Core.redrawQueued = false
        -- One queued pass serves a whole burst of item data, so the decision
        -- is re-run before the bar is repainted.
        if type(ns.Keys) == "table" and type(ns.Keys.Evaluate) == "function" then
            ns.Keys.Evaluate()
        end
        if ns.Bar ~= nil and type(ns.Bar.Refresh) == "function" then
            ns.Bar.Refresh()
        end
    end
    if Core.redrawQueued then
        return
    end
    local timer = _G.C_Timer
    if type(timer) == "table" and type(timer.After) == "function" then
        Core.redrawQueued = true
        timer.After(Core.REDRAW_DELAY, redraw)
    else
        redraw()
    end
end

-- Feed one game event into the machine. Every branch except PLAYER_LOGIN does
-- nothing before the database exists, since there is nothing to compare a new
-- state against until the save was loaded. PLAYER_LOGIN also restores CVars:
-- an earlier session may have left them changed, and Evaluate finds no pole
-- worn after a relog and puts the defaults back.
function Core.OnEvent(event, ...)
    if event == "PLAYER_LOGIN" then
        _G.MehloFishingDB = ns.Data.EnsureDB(_G.MehloFishingDB)
        ns.db = _G.MehloFishingDB
        -- The install stamp is written once: a save that already carries a
        -- number keeps it, so the date stays the day the addon was installed.
        if type(ns.db) == "table" and type(ns.db.installed) ~= "number" then
            if type(_G.time) == "function" then
                ns.db.installed = _G.time()
            end
        end
        Core.RememberCharacter()
        ns.Keys.Init(Core.env, ns.db)
        Core.InstallClickHook()
        -- With no pole worn right after the relog, Evaluate restores the CVars
        -- the previous session changed.
        ns.Keys.Evaluate()
        if ns.Settings ~= nil and type(ns.Settings.Register) == "function" then
            ns.Settings.Register()
        end
        if ns.UI ~= nil and type(ns.UI.Init) == "function" then
            ns.UI.Init()
        end
        return
    end

    if ns.db == nil then
        return
    end

    -- Loading screens fire this before PLAYER_ENTERING_WORLD; marking the
    -- load here keeps the next hide from counting as a player close.
    if event == "PLAYER_LEAVING_WORLD" then
        if ns.UI ~= nil and type(ns.UI.LeavingWorld) == "function" then
            ns.UI.LeavingWorld()
        end
        return
    end

    if event == "PLAYER_LOGOUT" then
        ns.Keys.OnLogout()
        return
    end
    if event == "LOOT_OPENED" then
        Core.RecordLoot()
        return
    end
    if event == "LOOT_CLOSED" then
        -- Allow the next loot window to count again.
        Core.lootRecorded = false
        return
    end
    if event == "PLAYER_REGEN_DISABLED" then
        -- Detach before lockdown, so the rows cannot touch protected frames.
        if ns.Rows ~= nil and type(ns.Rows.Detach) == "function" then
            ns.Rows.Detach()
        end
        ns.Keys.OnCombatStart()
        -- The window greys its equip, apply and picker buttons in combat, so
        -- it must repaint on both edges of a fight.
        if ns.Bar ~= nil and type(ns.Bar.Refresh) == "function" then
            ns.Bar.Refresh(true)
        end
        return
    end
    if event == "PLAYER_REGEN_ENABLED" then
        -- Reattach happens outside lockdown, then the owed refresh runs and
        -- the window repaints to ungrey its buttons.
        if ns.Rows ~= nil and type(ns.Rows.Attach) == "function" then
            ns.Rows.Attach()
        end
        ns.Keys.OnCombatEnd()
        -- The window greys its equip, apply and picker buttons in combat, so
        -- it must repaint on both edges of a fight.
        if ns.Bar ~= nil and type(ns.Bar.Refresh) == "function" then
            ns.Bar.Refresh()
        end
        return
    end
    if event == "PLAYER_LEVEL_UP" then
        -- The saved level goes stale on the last hit of leveling; refresh it.
        Core.RememberCharacter()
        return
    end
    if event == "ZONE_CHANGED_NEW_AREA" then
        -- Leaving the zone ends the session for good, even if the window was closed.
        if ns.Session ~= nil and type(_G.time) == "function" then
            local zone = Core.CurrentZone()
            if zone ~= nil then
                ns.Session.Observe(zone, _G.time())
            end
        end
        -- An open window must stop showing the old zone's fish.
        if ns.Bar ~= nil and type(ns.Bar.Refresh) == "function" then
            ns.Bar.Refresh()
        end
        return
    end
    if event == "UNIT_SPELLCAST_CHANNEL_START" or event == "UNIT_SPELLCAST_CHANNEL_STOP" or event == "UNIT_INVENTORY_CHANGED" then
        -- Registration is limited to the player, so the unit is never compared
        -- here: another unit's event can carry a hidden token that errors.
        ns.Keys.Evaluate()
        return
    end

    -- A failed item-name load must not ask again without end; a burst of
    -- loads shares one queued evaluate and redraw.
    if event == "GET_ITEM_INFO_RECEIVED" then
        if select(2, ...) == false then
            return
        end
        Core.QueueRedraw()
        return
    end

    -- Everything else ("PLAYER_ENTERING_WORLD", "BAG_UPDATE_DELAYED",
    -- "PLAYER_EQUIPMENT_CHANGED", "PLAYER_SOFT_INTERACT_CHANGED",
    -- "UPDATE_BINDINGS") only means some input the decision reads moved, so
    -- evaluate again.
    ns.Keys.Evaluate()

    -- Entering the world is the one fall-through event that also reopens the
    -- bar, one frame later, so the game's own close cannot win.
    if event == "PLAYER_ENTERING_WORLD"
        and ns.UI ~= nil
        and type(ns.UI.EnteredWorld) == "function" then
        ns.UI.EnteredWorld()
    end

    -- A weapon swap mid-fight must repaint the window even though Evaluate
    -- does nothing in combat.
    if (event == "PLAYER_EQUIPMENT_CHANGED" or event == "BAG_UPDATE_DELAYED")
        and type(_G.InCombatLockdown) == "function"
        and _G.InCombatLockdown() == true then
        Core.QueueRedraw()
    end
end

-- Listen for the release of a right-click after the game already handled it.
-- Why a post-hook: the addon only hears about the click once the world frame
-- finished processing it, so a single right-click is never changed or
-- swallowed; the hook can at most add the double-cast override for a genuine
-- second press inside the short window. Installed once, and only when the
-- world frame offers HookScript.
function Core.InstallClickHook()
    if Core.hooked == true then
        return
    end
    Core.hooked = true
    local world = _G.WorldFrame
    if type(world) ~= "table" or type(world.HookScript) ~= "function" then
        return
    end
    world:HookScript("OnMouseUp", function(_, button)
        if button ~= "RightButton" then
            return
        end
        local mouseoverExists = false
        if type(_G.UnitExists) == "function" then
            mouseoverExists = _G.UnitExists("mouseover") == true
        end
        -- The world tooltip is up for units and objects alike: a mailbox, a
        -- node or any other object under the cursor shows it without a unit
        -- existing, so a shown GameTooltip also counts as something under the
        -- mouse.
        if mouseoverExists == false
            and type(_G.GameTooltip) == "table"
            and type(_G.GameTooltip.IsShown) == "function"
            and _G.GameTooltip:IsShown() == true then
            mouseoverExists = true
        end
        ns.Keys.OnRightClickUp(mouseoverExists)
    end)
end

-- Read-only accessor for other Mehlo addons: the saved catches of one
-- character, or of the logged-in one when no guid is given. Shape is zone ->
-- item ID -> { count, first, last }, a fresh copy each call. Wrapped in a pcall
-- so this never throws into whoever asked; a failure answers an empty table.
function _G.MehloFishing_GetCatches(guid)
    local ok, result = pcall(function()
        local id = guid or Core.PlayerGUID()
        return ns.Catches.Copy(ns.db, id)
    end)
    if ok then
        return result
    end
    return {}
end

-- Compartment click: show or hide the catch log when the UI wrote it, and do
-- nothing silently otherwise, since the UI file loads after this one.
function _G.MehloFishing_OnCompartmentClick()
    if ns.UI ~= nil and type(ns.UI.ToggleCatches) == "function" then
        ns.UI.ToggleCatches()
    end
end

ns.Core = Core