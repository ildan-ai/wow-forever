local _, ns = ...

local Data = ns.Data
local Env = {}

-- The real client side of the Keys environment: this file is where the game
-- globals are actually touched, while Keys.lua itself never reads one global.
-- Every client function is checked with a type test before it is called and
-- every call that may throw runs inside a pcall, so a missing or broken API
-- gives the neutral answer (nil or false) instead of an error. Globals are
-- read lazily as _G.Name inside functions only, never at load time, so loading
-- this file under plain LuaJIT calls no client function at all. Two hard rules
-- shape everything below: no Blizzard bag function other than the two C_Container
-- reads is ever used, and bindings are only written as overrides on the addon's
-- own owner frame, never by changing a binding the player made themselves.

-- Build the frames the one key works through: the key button that carries the
-- macro for one press, the lure button that applies the enchant and casts, and
-- the owner frame that holds the override bindings. When the client has no
-- CreateFrame nothing is created and an empty table comes back, so callers can
-- still ask for the pieces without crashing. Returns
-- { keyButton = ..., lureButton = ..., owner = ... }.
function Env.CreateFrames()
    local frames = {}
    if type(_G.CreateFrame) ~= "function" then
        return frames
    end

    -- Both buttons register clicks in their released form, because only the
    -- release decides which of the cast or loot actions runs.
    frames.keyButton = _G.CreateFrame("Button", "MehloFishingKey", _G.UIParent, "SecureActionButtonTemplate")
    if type(frames.keyButton.RegisterForClicks) == "function" then
        frames.keyButton:RegisterForClicks("AnyUp")
    end

    frames.lureButton = _G.CreateFrame("Button", "MehloFishingLure", _G.UIParent, "SecureActionButtonTemplate")
    if type(frames.lureButton.RegisterForClicks) == "function" then
        frames.lureButton:RegisterForClicks("AnyUp")
    end

    -- The owner frame is secure and state driven. A state driver fires a state
    -- change when combat starts or ends; the state handler clears the override
    -- bindings on its own the moment combat begins, since addon code cannot be
    -- trusted to write overrides in combat. The addon puts them back after
    -- combat when it evaluates again.
    frames.owner = _G.CreateFrame("Frame", "MehloFishingOwner", _G.UIParent, "SecureHandlerStateTemplate")
    pcall(function()
        frames.owner:SetAttribute("_onstate-combat", "if newstate == \"1\" then self:ClearBindings() end")
    end)
    if type(_G.RegisterStateDriver) == "function" then
        pcall(_G.RegisterStateDriver, frames.owner, "combat", "[combat] 1; 0")
    end

    return frames
end

-- Point a button at a macro, or clear it again. With text set the button becomes
-- a macro button carrying the given text; with nil the macro is removed so the
-- press does nothing of the addon's own. Only SetAttribute is used, so the
-- button stays secure and the player's own setup is untouched.
function Env.SetMacro(button, text)
    if type(button) ~= "table" then
        return
    end
    button:SetAttribute("type", text and "macro" or nil)
    button:SetAttribute("macrotext", text)
end

-- Whether the player is channeling the Fishing spell right now. The channel
-- info is read inside a pcall because the unit query may throw on some clients;
-- a failing read answers false, which keeps any decision away from fishing
-- specific handling. True when the channeling spell id is one of the known
-- Fishing ranks or the channel name itself says Fishing.
function Env.IsFishingChannel()
    if type(_G.UnitChannelInfo) ~= "function" then
        return false
    end
    local ok, name, _, _, _, _, _, spellID = pcall(_G.UnitChannelInfo, "player")
    if not ok then
        return false
    end
    if Data.FISHING_SPELLS[spellID] == true then
        return true
    end
    if name == "Fishing" then
        return true
    end
    return false
end

-- Total counts of every item carried over the bags, mapped itemID to count.
-- Only the two C_Container reads are used, the same way Mehlo Bags reads bags,
-- so no Blizzard bag function is touched anywhere else. Each slot info is nil or
-- a table whose stackCount is counted when it is a number and taken as one
-- otherwise. A client without C_Container answers an empty table.
function Env.BagCounts()
    local counts = {}
    local container = _G.C_Container
    if type(container) ~= "table" then
        return counts
    end
    if type(container.GetContainerNumSlots) ~= "function" or type(container.GetContainerItemInfo) ~= "function" then
        return counts
    end
    local lastBag = _G.NUM_BAG_SLOTS or 4
    for bag = 0, lastBag do
        local numSlots = container.GetContainerNumSlots(bag)
        if type(numSlots) == "number" then
            for slot = 1, numSlots do
                local info = container.GetContainerItemInfo(bag, slot)
                if type(info) == "table" and type(info.itemID) == "number" then
                    local amount = type(info.stackCount) == "number" and info.stackCount or 1
                    counts[info.itemID] = (counts[info.itemID] or 0) + amount
                end
            end
        end
    end
    return counts
end

-- Build the environment the Keys machine drives against: a table with exactly
-- the functions Keys.lua asks for, each reading the real client the safe way.
-- frames must be the table from Env.CreateFrames, since the button writers need
-- those frames to touch. Every entry follows the contract documented at the top
-- of Keys.lua.
function Env.Build(frames)
    local env = {}

    -- Combat check: true only when the client reports it and the flag says so.
    env.inCombat = function()
        return type(_G.InCombatLockdown) == "function" and _G.InCombatLockdown() == true
    end

    -- CVars are read and written only when the client offers them, and a missing
    -- read gives nil rather than throwing.
    env.getCVar = function(name)
        if type(_G.GetCVar) ~= "function" then
            return nil
        end
        return _G.GetCVar(name)
    end
    env.setCVar = function(name, value)
        if type(_G.SetCVar) ~= "function" then
            return
        end
        _G.SetCVar(name, value)
    end

    -- The keys currently bound to the fish key press, collected into a list. A
    -- missing GetBindingKey answers an empty list, so hasKey sees no binding.
    env.fishKeys = function()
        local keys = {}
        if type(_G.GetBindingKey) ~= "function" then
            return keys
        end
        local k1, k2 = _G.GetBindingKey("CLICK MehloFishingKey:LeftButton")
        if k1 ~= nil then
            keys[#keys + 1] = k1
        end
        if k2 ~= nil then
            keys[#keys + 1] = k2
        end
        return keys
    end

    -- Bag totals come straight from the shared reader above.
    env.bagCounts = Env.BagCounts

    -- The item worn in the main hand slot, or nil when nothing is there.
    env.equippedID = function()
        if type(_G.GetInventoryItemID) ~= "function" then
            return nil
        end
        return _G.GetInventoryItemID("player", 16) or nil
    end

    -- Whether the player is dead or a ghost, read inside a pcall because the
    -- unit query may throw on some clients; a failing read or a missing global
    -- answers false, so an unknown answer never reads as dead. True only when
    -- the client reports the player is dead or a ghost.
    env.isDead = function()
        if type(_G.UnitIsDeadOrGhost) ~= "function" then
            return false
        end
        local ok, dead = pcall(_G.UnitIsDeadOrGhost, "player")
        if not ok then
            return false
        end
        return dead == true
    end

    -- Channeling shares the spell check defined once above.
    env.channeling = Env.IsFishingChannel

    -- The name of the soft interact target. Without a soft target the interact
    -- key does nothing anyway, and a client that cannot name the target must not
    -- block looting, so both cases answer nil rather than forcing a verdict.
    env.softTargetName = function()
        if type(_G.UnitExists) ~= "function" or type(_G.UnitName) ~= "function" then
            return nil
        end
        local ok, exists = pcall(_G.UnitExists, "softinteract")
        if not ok or exists ~= true then
            return nil
        end
        local name = _G.UnitName("softinteract")
        if type(name) == "string" then
            return name
        end
        return nil
    end

    -- Whether a temporary enchant sits on the weapon. Only the first return of
    -- the enchant read is judged; the call runs inside a pcall and any failure
    -- answers false, so the lure is offered rather than wrongly skipped.
    env.mainHandEnchanted = function()
        if type(_G.GetWeaponEnchantInfo) ~= "function" then
            return false
        end
        local ok, enchanted = pcall(_G.GetWeaponEnchantInfo)
        if not ok then
            return false
        end
        return enchanted == true
    end

    -- The name behind an item id. The cached lookup is preferred when present,
    -- otherwise the older single call; a result that is not a string gives nil
    -- so unknown items stay invisible to the lure picker.
    env.itemName = function(id)
        local name = nil
        if type(_G.C_Item) == "table" and type(_G.C_Item.GetItemNameByID) == "function" then
            name = _G.C_Item.GetItemNameByID(id)
        elseif type(_G.GetItemInfo) == "function" then
            name = _G.GetItemInfo(id)
        end
        if type(name) == "string" then
            return name
        end
        return nil
    end

    -- Write the one key button and the lure button through the shared macro
    -- writer, so a press either runs the decided macro or does nothing.
    env.setKeyButton = function(text)
        Env.SetMacro(frames.keyButton, text)
    end
    env.setLureButton = function(text)
        Env.SetMacro(frames.lureButton, text)
    end

    -- Drop every override sitting on the owner frame, so an old decision never
    -- leaves a binding behind. The player's own bindings are never touched.
    env.clearOverrides = function()
        if type(frames.owner) ~= "table" then
            return
        end
        if type(_G.ClearOverrideBindings) ~= "function" then
            return
        end
        pcall(_G.ClearOverrideBindings, frames.owner)
    end

    -- Bind the given keys to Interact With Target on the owner frame only, for
    -- the loot step of the one key.
    env.overrideInteract = function(keys)
        if type(frames.owner) ~= "table" or type(_G.SetOverrideBinding) ~= "function" then
            return
        end
        if type(keys) ~= "table" then
            return
        end
        for index = 1, #keys do
            local key = keys[index]
            if key ~= nil then
                pcall(_G.SetOverrideBinding, frames.owner, false, key, "INTERACTTARGET")
            end
        end
    end

    -- Bind a key to the Fishing spell on the owner frame only, for the second
    -- click of a double click.
    env.overrideCast = function(key)
        if type(frames.owner) ~= "table" then
            return
        end
        if type(_G.SetOverrideBindingSpell) ~= "function" then
            return
        end
        pcall(_G.SetOverrideBindingSpell, frames.owner, false, key, "Fishing")
    end

    -- Run a callback later through the client timer when it exists, so a window
    -- can expire cleanly; with no timer the callback simply runs at once.
    env.after = function(seconds, fn)
        if type(_G.C_Timer) == "table" and type(_G.C_Timer.After) == "function" then
            _G.C_Timer.After(seconds, fn)
            return
        end
        fn()
    end

    return env
end

ns.Env = Env