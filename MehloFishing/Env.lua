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
-- macro for one press, the lure button that applies the enchant and casts, the
-- equip button that wears the pole, and the owner frame that holds the override
-- bindings. When the client has no CreateFrame nothing is created and an empty
-- table comes back, so callers can still ask for the pieces without crashing.
-- Returns
-- { keyButton = ..., lureButton = ..., equipButton = ..., owner = ... }.
function Env.CreateFrames()
    local frames = {}
    if type(_G.CreateFrame) ~= "function" then
        return frames
    end

    -- Both buttons register both click edges: the template picks whichever edge
    -- the ActionButtonUseKeyDown setting asks for (key presses act on key down
    -- with that setting on and on key up without it), so a key binding fires in
    -- both settings; mouse clicks still act on release.
    frames.keyButton = _G.CreateFrame("Button", "MehloFishingKey", _G.UIParent, "SecureActionButtonTemplate")
    if type(frames.keyButton.RegisterForClicks) == "function" then
        frames.keyButton:RegisterForClicks("AnyUp", "AnyDown")
    end

    -- The lure and equip buttons carry the panel template too, so they look
    -- and click like the key button; the key button stays on the plain secure
    -- template.
    frames.lureButton = _G.CreateFrame("Button", "MehloFishingLure", _G.UIParent, "UIPanelButtonTemplate,SecureActionButtonTemplate")
    if type(frames.lureButton.RegisterForClicks) == "function" then
        frames.lureButton:RegisterForClicks("AnyUp", "AnyDown")
    end

    -- The equip button gets the same click registration as the other two so a
    -- key binding fires in both ActionButtonUseKeyDown settings.
    frames.equipButton = _G.CreateFrame("Button", "MehloFishingEquip", _G.UIParent, "UIPanelButtonTemplate,SecureActionButtonTemplate")
    if type(frames.equipButton.RegisterForClicks) == "function" then
        frames.equipButton:RegisterForClicks("AnyUp", "AnyDown")
    end

    -- The owner frame is secure and state driven. A state driver fires a state
    -- change when combat starts or ends; the state handler clears the override
    -- bindings on its own the moment combat begins, since addon code cannot be
    -- trusted to write overrides in combat. The addon puts them back after
    -- combat when it evaluates again.
    frames.owner = _G.CreateFrame("Frame", "MehloFishingOwner", _G.UIParent, "SecureHandlerStateTemplate")
    pcall(function()
        -- The driver delivers the state as a number, so the check compares
        -- against the number, not the string.
        frames.owner:SetAttribute("_onstate-combat", "if newstate == 1 then self:ClearBindings() end")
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
        -- Secret values cannot be compared or shown, and a name that cannot be
        -- read must not block looting, so they answer nil before any check.
        if type(_G.issecretvalue) == "function" and _G.issecretvalue(name) then
            return nil
        end
        if type(name) == "string" then
            return name
        end
        return nil
    end

    -- Read the temporary enchant on the main hand once, in the shape the newer
    -- client API offers. The newer read is preferred when it exists; the older
    -- multi-return call is the fallback. A throwing or unreadable answer gives
    -- false, so an unknown state never reads as enchanted.
    local function mainHandEnchant()
        if type(_G.C_PaperDollInfo) == "table" and type(_G.C_PaperDollInfo.GetTemporaryEnchantmentInfo) == "function" then
            local ok, info = pcall(_G.C_PaperDollInfo.GetTemporaryEnchantmentInfo, 16)
            if not ok or type(info) ~= "table" then
                return false
            end
            return true, info.enchantID, info.remainingTimeMs
        end
        if type(_G.GetWeaponEnchantInfo) ~= "function" then
            return false
        end
        local ok, hasMain, expirationMs, _, enchantID = pcall(_G.GetWeaponEnchantInfo)
        if not ok or hasMain ~= true then
            return false
        end
        return true, enchantID, expirationMs
    end

    -- Whether a temporary enchant sits on the weapon. Only the single verdict
    -- from the shared enchant read is judged, so the lure is offered rather
    -- than wrongly skipped on any failure.
    env.mainHandEnchanted = function()
        return mainHandEnchant() == true
    end

    -- The lure enchant on the main hand: the shared enchant read gives the
    -- enchant id and the time left in milliseconds. Returns both only when the
    -- main hand really carries one and both are numbers; every other answer
    -- (missing API, throwing call, no enchant) gives nil.
    env.lureInfo = function()
        local enchanted, enchantID, timeLeftMs = mainHandEnchant()
        if enchanted ~= true then
            return nil
        end
        if type(enchantID) ~= "number" or type(timeLeftMs) ~= "number" then
            return nil
        end
        return enchantID, timeLeftMs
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

    -- The icon behind an item id. The cached lookup is preferred when present,
    -- otherwise the older single call; a result that is not a number or a
    -- non-empty string gives nil, so unknown items never point the window at a
    -- missing texture.
    env.itemIcon = function(id)
        local icon = nil
        if type(_G.C_Item) == "table" and type(_G.C_Item.GetItemIconByID) == "function" then
            icon = _G.C_Item.GetItemIconByID(id)
        elseif type(_G.GetItemIcon) == "function" then
            icon = _G.GetItemIcon(id)
        end
        if type(icon) == "number" then
            return icon
        end
        if type(icon) == "string" and icon ~= "" then
            return icon
        end
        return nil
    end

    -- Write the key, lure and equip buttons through the shared macro writer, so
    -- a press either runs the decided macro or does nothing.
    env.setKeyButton = function(text)
        Env.SetMacro(frames.keyButton, text)
    end
    env.setLureButton = function(text)
        Env.SetMacro(frames.lureButton, text)
    end
    env.setEquipButton = function(text)
        Env.SetMacro(frames.equipButton, text)
    end

    -- Whether the right mouse button is physically down right now. True only
    -- when the client reports the flag as true; any missing read answers false,
    -- which keeps the BUTTON2 handling below on the safe (clearing) side.
    env.rightDown = function()
        if type(_G.IsMouseButtonDown) ~= "function" then
            return false
        end
        return _G.IsMouseButtonDown("RightButton") == true
    end

    -- Run fn on the first frame the right button is up. A deferred clear cannot
    -- run while the button is still held: releasing the press would then land
    -- on the game's own turn-or-action instead of the override, which strands
    -- the player in mouselook forever. Without a usable timer env.after runs
    -- callbacks at once, so waiting that way would recurse without bound; here
    -- fn is called directly instead, since nothing can be waited for anyway.
    env.afterRelease = function(fn)
        local timer = _G.C_Timer
        if type(timer) ~= "table" or type(timer.After) ~= "function" then
            fn()
            return
        end
        local function step()
            if env.rightDown() then
                env.after(0, step)
            else
                fn()
            end
        end
        env.after(0, step)
    end

    -- Whether anything sits under the mouse pointer right now: a unit exists at
    -- "mouseover" or the game tooltip is shown, which also covers objects like
    -- mailboxes and nodes that show a tooltip without any unit existing. Used
    -- to decide whether the right-click belongs to the world rather than to the
    -- double-click machine; false when neither answer can be read.
    env.mouseOver = function()
        if type(_G.UnitExists) == "function" then
            local ok, exists = pcall(_G.UnitExists, "mouseover")
            if ok and exists == true then
                return true
            end
        end
        if type(_G.GameTooltip) == "table" and type(_G.GameTooltip.IsShown) == "function" then
            local ok, shown = pcall(_G.GameTooltip.IsShown, _G.GameTooltip)
            if ok and shown == true then
                return true
            end
        end
        return false
    end

    -- Stop a mouselook that got stuck. Changing the BUTTON2 binding under a
    -- held press makes the release go elsewhere and the client can stay in
    -- mouselook with the camera spinning; the stop call unwedges it once the
    -- button is really up. Never called while the button is down: interrupting
    -- mid-press is what recreates the stuck state in the first place.
    local function healMouselook()
        if type(_G.IsMouselooking) ~= "function" or _G.IsMouselooking() ~= true then
            return
        end
        if type(_G.MouselookStop) ~= "function" then
            return
        end
        if env.rightDown() then
            return
        end
        -- An ordinary left-button camera drag is not the addon's to stop.
        if type(_G.IsMouseButtonDown) == "function" and _G.IsMouseButtonDown("LeftButton") == true then
            return
        end
        pcall(_G.MouselookStop)
    end

    -- Drop every override sitting on the owner frame, so an old decision never
    -- leaves a binding behind. The player's own bindings are never touched.
    -- When a BUTTON2 override is live and the right button is physically down
    -- the full wipe must not happen: the press went to the game, so clearing
    -- the binding mid-hold sends the release to the wrong action and leaves
    -- the player stuck in mouselook. Only the interact keys, which the press
    -- never claimed, are cleared now; the BUTTON2 clear is deferred until the
    -- button is actually released.
    env.clearOverrides = function()
        if type(frames.owner) ~= "table" then
            return
        end
        if frames.button2 == true and env.rightDown() then
            -- Clear only the remembered interact keys by hand, so the deferred
            -- BUTTON2 clear below stays the single writer of that binding.
            if type(_G.SetOverrideBinding) == "function" then
                for index = 1, #(frames.interactKeys or {}) do
                    local key = frames.interactKeys[index]
                    if key ~= nil then
                        pcall(_G.SetOverrideBinding, frames.owner, false, key, nil)
                    end
                end
            end
            frames.interactKeys = {}
            local token = frames.button2Token
            env.afterRelease(function()
                -- The token check drops a stale deferral: if another set or
                -- clear already replaced this deferral, this one must not fire.
                if frames.button2 == true and frames.button2Token == token then
                    -- Combat lockdown may have begun while the release was
                    -- waited for; the combat state handler has already cleared
                    -- the binding then, and writing an override now is not
                    -- allowed. The flag and the mouselook cleanup still apply.
                    if not env.inCombat() then
                        pcall(_G.SetOverrideBinding, frames.owner, false, "BUTTON2", nil)
                    end
                    frames.button2 = false
                    -- With the binding finally gone the release lands where the
                    -- press started, but the client may still sit in mouselook,
                    -- so the stop call cleans that up.
                    healMouselook()
                end
            end)
            return
        end
        if type(_G.ClearOverrideBindings) ~= "function" then
            return
        end
        pcall(_G.ClearOverrideBindings, frames.owner)
        frames.interactKeys = {}
        if frames.button2 == true then
            frames.button2 = false
            healMouselook()
        end
    end

    -- Bind the given keys to Interact With Target on the owner frame only, for
    -- the loot step of the one key. The keys are also remembered in a plain
    -- copy so a mid-hold clear can undo exactly these bindings by hand instead
    -- of wiping the whole owner frame.
    env.overrideInteract = function(keys)
        if type(frames.owner) ~= "table" or type(_G.SetOverrideBinding) ~= "function" then
            return
        end
        if type(keys) ~= "table" then
            return
        end
        local remembered = {}
        for index = 1, #keys do
            local key = keys[index]
            if key ~= nil then
                pcall(_G.SetOverrideBinding, frames.owner, false, key, "INTERACTTARGET")
                remembered[#remembered + 1] = key
            end
        end
        frames.interactKeys = remembered
    end

    -- Bind a key to the Fishing spell on the owner frame only, for the second
    -- click of a double click. BUTTON2 is refused while the right button is
    -- already down: the press has gone to the game's turn-or-action, so binding
    -- now would aim the upcoming release at this cast and strand the player in
    -- mouselook when they let go. Other keys behave as before and report success.
    env.overrideCast = function(key)
        if type(frames.owner) ~= "table" then
            return
        end
        if type(_G.SetOverrideBindingSpell) ~= "function" then
            return
        end
        if key == "BUTTON2" then
            if env.rightDown() then
                return false
            end
            -- A throwing set must not leave the token or the flag claiming an
            -- override that never landed.
            local ok = pcall(_G.SetOverrideBindingSpell, frames.owner, false, key, "Fishing")
            if not ok then
                return false
            end
            frames.button2 = true
            frames.button2Token = (frames.button2Token or 0) + 1
            return true
        end
        pcall(_G.SetOverrideBindingSpell, frames.owner, false, key, "Fishing")
        return true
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