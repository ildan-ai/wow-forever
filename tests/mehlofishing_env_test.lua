local ns = ...

-- The Env layer: the one place where game globals are actually touched. Every
-- call is checked with a type test and every fallible read runs inside pcall,
-- so a missing or broken API gives the neutral answer instead of an error. Two
-- hard rules shape everything here: no Blizzard bag function other than the two
-- C_Container reads is ever used, and bindings are only written as overrides on
-- the addon's own owner frame, never by changing a binding the player made.

-- Build a recording frame that stores script handlers, attributes, hooks, and
-- records every method call in frame.calls. Used for UIParent, WorldFrame, and
-- any frame CreateFrame returns.
local function fakeFrame()
    local frame = {
        calls = {},
        scripts = {},
        attrs = {},
        hooks = {},
    }
    -- __index metatable turns any unknown method access into a recording stub.
    setmetatable(frame, {
        __index = function(_, key)
            return function(self, ...)
                table.insert(self.calls, { method = key, ... })
                return nil
            end
        end,
    })
    -- Explicitly store SetScript, SetAttribute, HookScript so they behave as
    -- described (store rather than just record).
    function frame:SetScript(name, handler)
        self.scripts[name] = handler
    end
    function frame:SetAttribute(key, value)
        self.attrs[key] = value
    end
    function frame:HookScript(name, handler)
        self.hooks[name] = handler
    end
    return frame
end

-- Helper: run fn inside a fresh client world, save all _G fields we will touch,
-- restore them even when fn errors (pcall then rethrow).
local function withClient(fn)
    local saved = {}
    local fields = {
        "CreateFrame", "UIParent", "WorldFrame", "RegisterStateDriver",
        "InCombatLockdown", "GetCVar", "SetCVar", "GetBindingKey",
        "SetOverrideBinding", "SetOverrideBindingSpell", "ClearOverrideBindings",
        "SetBinding", "C_Timer", "UnitChannelInfo", "UseContainerItem",
        "PickupContainerItem", "NUM_BAG_SLOTS", "C_Container", "UnitExists",
        "UnitName", "GetInventoryItemID", "GetWeaponEnchantInfo", "GetItemInfo",
        "C_Item", "UnitIsDeadOrGhost", "GetItemIcon",
        "IsMouseButtonDown", "IsMouselooking", "MouselookStop",
        "GameTooltip",
    }
    for _, name in ipairs(fields) do
        saved[name] = _G[name]
    end

    local ok, err = pcall(fn)
    -- Restore before checking ok so we never leak stubs.
    for _, name in ipairs(fields) do
        _G[name] = saved[name]
    end
    if not ok then
        error(err, 2)
    end
end

-- put and restore set one global and put it back afterwards, in the style of
-- tests/mehlofishing_resize_test.lua. Saved once per name so a second put of
-- the same name keeps the first saved value.
local savedG = {}
local function put(name, value)
    if savedG[name] == nil then
        savedG[name] = { has = _G[name] ~= nil, old = _G[name] }
    end
    _G[name] = value
end
local function restoreAll()
    for name, r in pairs(savedG) do
        if r.has then _G[name] = r.old else _G[name] = nil end
    end
    savedG = {}
end

-- Load all addon files into a fresh namespace. Must be called inside withClient
-- so that loading does not trip over missing globals (Env reads none at load
-- time, but safety first).
local function loadAll(fish)
    local order = { "Data", "Catches", "Cvars", "Keys", "Env" }
    for _, f in ipairs(order) do
        local path = "MehloFishing/" .. f .. ".lua"
        local chunk = assert(loadfile(path), "cannot load " .. path)
        chunk("MehloFishing", fish)
    end
end

return {
    -- 1. Frames are built correctly: three secure buttons and one state-driven
    --    owner frame, with the right attributes and state driver registered.
    env_create_frames_builds_the_secure_frames = function(_, assert_eq)
        withClient(function()
            local created = {}
            local stateDrivers = {}

            _G.CreateFrame = function(kind, name, parent, template)
                local frame = fakeFrame()
                table.insert(created, { kind = kind, name = name, template = template })
                return frame
            end
            _G.UIParent = fakeFrame()
            _G.WorldFrame = fakeFrame()
            _G.RegisterStateDriver = function(frame, state, rule)
                table.insert(stateDrivers, { frame = frame, state = state, rule = rule })
            end

            local fish = {}
            loadAll(fish)

            local frames = fish.Env.CreateFrames()
            assert_eq(type(frames.keyButton), "table")
            assert_eq(type(frames.lureButton), "table")
            assert_eq(type(frames.equipButton), "table")
            assert_eq(type(frames.owner), "table")

            -- Four frames created: key button, lure button, equip button, owner.
            assert_eq(#created, 4)

            -- First three are Button/MehloFishingKey, Button/MehloFishingLure
            -- and Button/MehloFishingEquip; the lure and equip buttons use the
            -- secure panel button template.
            assert_eq(created[1].kind, "Button")
            assert_eq(created[1].name, "MehloFishingKey")
            assert_eq(created[1].template, "SecureActionButtonTemplate")
            assert_eq(created[2].kind, "Button")
            assert_eq(created[2].name, "MehloFishingLure")
            assert_eq(created[2].template, "UIPanelButtonTemplate,SecureActionButtonTemplate")
            assert_eq(created[3].kind, "Button")
            assert_eq(created[3].name, "MehloFishingEquip")
            assert_eq(created[3].template, "UIPanelButtonTemplate,SecureActionButtonTemplate")

            -- Fourth is Frame/MehloFishingOwner with SecureHandlerStateTemplate.
            assert_eq(created[4].kind, "Frame")
            assert_eq(created[4].name, "MehloFishingOwner")
            assert_eq(created[4].template, "SecureHandlerStateTemplate")

            -- Owner has the _onstate-combat attribute.
            assert_eq(
                frames.owner.attrs["_onstate-combat"],
                'if newstate == 1 then self:ClearBindings() end'
            )

            -- RegisterStateDriver was called once with (owner, combat, rule).
            assert_eq(#stateDrivers, 1)
            assert_eq(stateDrivers[1].frame, frames.owner)
            assert_eq(stateDrivers[1].state, "combat")
            assert_eq(stateDrivers[1].rule, "[combat] 1; 0")
        end)
    end,

    -- 2. Bag counts read only through C_Container.GetContainerNumSlots and
    --    GetContainerItemInfo; UseContainerItem and PickupContainerItem would
    --    error if touched. Counts come out as {[itemID]=count}.
    env_bag_counts_reads_only_the_container_api = function(_, assert_eq)
        withClient(function()
            _G.C_Container = {
                GetContainerNumSlots = function(bag)
                    -- Every bag has exactly 2 slots for this test.
                    return 2
                end,
                GetContainerItemInfo = function(bag, slot)
                    -- Slot 1 of bag 0 holds one item 6256, slot 2 holds 5 of 6529.
                    -- All other slots are empty (nil).
                    if bag == 0 and slot == 1 then
                        return { itemID = 6256, stackCount = 1 }
                    end
                    if bag == 0 and slot == 2 then
                        return { itemID = 6529, stackCount = 5 }
                    end
                    return nil
                end,
            }
            _G.USECONTAINERITEM_STUB = function() error("UseContainerItem called") end
            _G.PICKUPCONTAINERITEM_STUB = function() error("PickupContainerItem called") end
            -- Alias under the names Env might use:
            _G.UseContainerItem = _G.USECONTAINERITEM_STUB
            _G.PickupContainerItem = _G.PICKUPCONTAINERITEM_STUB

            local fish = {}
            loadAll(fish)

            local counts = fish.Env.BagCounts()
            assert_eq(counts[6256], 1)
            assert_eq(counts[6529], 5)
        end)
    end,

    -- 3. IsFishingChannel returns true when UnitChannelInfo reports the Fishing
    --    spell (id 7620 in position 8), false for another channel, false when
    --    the stub throws, and false when no stub exists.
    env_is_fishing_channel = function(_, assert_eq)
        withClient(function()
            local fish = {}
            loadAll(fish)

            -- (a) Channel info says Fishing, spell id 7620 in 8th position.
            _G.UnitChannelInfo = function(unit)
                -- Return values: name, icon, startTime, endTime, ... , spellID at 8th.
                return "Fishing", nil, nil, nil, nil, nil, nil, 7620
            end
            assert_eq(fish.Env.IsFishingChannel(), true)

            -- (b) Another channel: not fishing.
            _G.UnitChannelInfo = function(unit)
                return "Drinking", nil, nil, nil, nil, nil, nil, 9999
            end
            assert_eq(fish.Env.IsFishingChannel(), false)

            -- (c) Stub throws: pcall catches it, answer is false.
            _G.UnitChannelInfo = function(unit)
                error("stub boom")
            end
            assert_eq(fish.Env.IsFishingChannel(), false)

            -- (d) No stub at all: false.
            _G.UnitChannelInfo = nil
            assert_eq(fish.Env.IsFishingChannel(), false)
        end)
    end,

    -- 4. Fish keys and soft target name: GetBindingKey returning two keys gives
    --    both; none gives empty list; softTargetName returns nil when
    --    UnitExists("softinteract") is false, and "Fishing Bobber" when it
    --    exists and is named that.
    env_fish_keys_and_soft_target = function(_, assert_eq)
        withClient(function()
            local fish = {}
            loadAll(fish)

            local frames = {
                keyButton = fakeFrame(),
                lureButton = fakeFrame(),
                owner = fakeFrame(),
            }
            local env = fish.Env.Build(frames)

            -- (a) GetBindingKey returns two keys.
            _G.GetBindingKey = function(action)
                if action == "CLICK MehloFishingKey:LeftButton" then
                    return "F9", "SHIFT-F9"
                end
                return nil
            end
            local keys = env.fishKeys()
            assert_eq(#keys, 2)
            assert_eq(keys[1], "F9")
            assert_eq(keys[2], "SHIFT-F9")

            -- (b) No binding: empty list.
            _G.GetBindingKey = function(action)
                return nil, nil
            end
            keys = env.fishKeys()
            assert_eq(#keys, 0)

            -- (c) softTargetName returns nil when UnitExists says no.
            _G.UnitExists = function(unit) return false end
            assert_eq(env.softTargetName(), nil)

            -- (d) softTargetName returns the name when it exists.
            _G.UnitExists = function(unit) return true end
            _G.UnitName = function(unit) return "Fishing Bobber" end
            assert_eq(env.softTargetName(), "Fishing Bobber")
        end)
    end,

    -- 5. Overrides never touch the player's bindings: SetBinding stub errors,
    --    and the override functions record their calls without throwing.
    env_overrides_never_touch_player_bindings = function(_, assert_eq)
        withClient(function()
            local recorded = {
                setOverrideBinding = {},
                setOverrideBindingSpell = {},
                clearOverrideBindings = {},
            }

            _G.SetBinding = function(...)
                error("player binding touched")
            end
            _G.SetOverrideBinding = function(frame, isPriority, key, action)
                table.insert(recorded.setOverrideBinding, {
                    frame = frame, isPriority = isPriority, key = key, action = action
                })
            end
            _G.SetOverrideBindingSpell = function(frame, isPriority, key, action)
                table.insert(recorded.setOverrideBindingSpell, {
                    frame = frame, isPriority = isPriority, key = key, action = action
                })
            end
            _G.ClearOverrideBindings = function(frame)
                table.insert(recorded.clearOverrideBindings, { frame = frame })
            end

            local ownerFrame = fakeFrame()
            local fish = {}
            loadAll(fish)

            local frames = {
                keyButton = fakeFrame(),
                lureButton = fakeFrame(),
                owner = ownerFrame,
            }
            local env = fish.Env.Build(frames)

            -- These three must never error (the SetBinding stub would fire).
            env.overrideInteract({ "F9", "SHIFT-F9" })
            env.overrideCast("BUTTON2")
            env.clearOverrides()

            -- Two SetOverrideBinding calls: F9 and SHIFT-F9, each mapped to INTERACTTARGET.
            assert_eq(#recorded.setOverrideBinding, 2)
            assert_eq(recorded.setOverrideBinding[1].frame, ownerFrame)
            assert_eq(recorded.setOverrideBinding[1].isPriority, false)
            assert_eq(recorded.setOverrideBinding[1].key, "F9")
            assert_eq(recorded.setOverrideBinding[1].action, "INTERACTTARGET")
            assert_eq(recorded.setOverrideBinding[2].frame, ownerFrame)
            assert_eq(recorded.setOverrideBinding[2].isPriority, false)
            assert_eq(recorded.setOverrideBinding[2].key, "SHIFT-F9")
            assert_eq(recorded.setOverrideBinding[2].action, "INTERACTTARGET")

            -- One SetOverrideBindingSpell call: BUTTON2 mapped to Fishing.
            assert_eq(#recorded.setOverrideBindingSpell, 1)
            assert_eq(recorded.setOverrideBindingSpell[1].frame, ownerFrame)
            assert_eq(recorded.setOverrideBindingSpell[1].isPriority, false)
            assert_eq(recorded.setOverrideBindingSpell[1].key, "BUTTON2")
            assert_eq(recorded.setOverrideBindingSpell[1].action, "Fishing")

            -- One ClearOverrideBindings call on the owner frame.
            assert_eq(#recorded.clearOverrideBindings, 1)
            assert_eq(recorded.clearOverrideBindings[1].frame, ownerFrame)
        end)
    end,

    -- 5a. Setting a BUTTON2 cast while the right button is already down is
    -- refused. The press has gone to the game's turn-or-action, so binding now
    -- would aim the upcoming release at this cast and strand the player in
    -- mouselook when they let go; no binding may be written at all. With the
    -- button up the same call writes one BindingSpell.
    cast_override_on_button2_refused_while_right_button_down = function(_, assert_eq)
        withClient(function()
            local spells = {}
            local rightDownFlag = true
            _G.IsMouseButtonDown = function(button)
                if button == "RightButton" then return rightDownFlag end
                return false
            end
            _G.SetOverrideBindingSpell = function(frame, isPriority, key, action)
                table.insert(spells, { frame = frame, key = key, action = action })
            end

            local ownerFrame = fakeFrame()
            local fish = {}
            loadAll(fish)
            local frames = {
                keyButton = fakeFrame(),
                lureButton = fakeFrame(),
                owner = ownerFrame,
            }
            local env = fish.Env.Build(frames)

            -- Button held: the set is refused, nothing written.
            assert_eq(env.overrideCast("BUTTON2"), false)
            assert_eq(#spells, 0)

            -- Button released: the set goes through and reports success.
            rightDownFlag = false
            assert_eq(env.overrideCast("BUTTON2"), true)
            assert_eq(#spells, 1)
            assert_eq(spells[1].frame, ownerFrame)
            assert_eq(spells[1].key, "BUTTON2")
            assert_eq(spells[1].action, "Fishing")
        end)
    end,

    -- 5b. Clearing while the right button is held keeps the BUTTON2 override in
    -- place until the release actually happens. Wiping mid-hold would send the
    -- release to the wrong action and leave the client spinning in mouselook;
    -- only the interact keys are cleared now, and the BUTTON2 clear plus the
    -- mouselook stop run once the button is really up.
    clearing_a_button2_override_waits_for_the_release = function(_, assert_eq)
        withClient(function()
            local recorded = {
                setOverrideBinding = {},
                clearOverrideBindings = {},
                mouselookStop = {},
            }
            local timerQueue = {}
            local rightDownFlag = false
            local looking = false
            _G.IsMouseButtonDown = function(button)
                if button == "RightButton" then return rightDownFlag end
                return false
            end
            _G.IsMouselooking = function() return looking end
            _G.MouselookStop = function()
                table.insert(recorded.mouselookStop, true)
            end
            _G.C_Timer = {
                After = function(_, fn)
                    table.insert(timerQueue, fn)
                end,
            }
            _G.SetOverrideBinding = function(frame, isPriority, key, action)
                table.insert(recorded.setOverrideBinding, {
                    frame = frame, isPriority = isPriority, key = key, action = action
                })
            end
            _G.SetOverrideBindingSpell = function() end
            _G.ClearOverrideBindings = function(frame)
                table.insert(recorded.clearOverrideBindings, { frame = frame })
            end

            local ownerFrame = fakeFrame()
            local fish = {}
            loadAll(fish)
            local frames = {
                keyButton = fakeFrame(),
                lureButton = fakeFrame(),
                owner = ownerFrame,
            }
            local env = fish.Env.Build(frames)

            -- Drain helper: run one frame of queued callbacks. The held-button
            -- wait re-queues itself every frame, so draining to empty would
            -- never finish; one frame per call matches the game's cadence.
            local function drainTimers()
                local batch = timerQueue
                timerQueue = {}
                for _, fn in ipairs(batch) do
                    fn()
                end
            end

            -- Set the BUTTON2 override with the button up.
            env.overrideCast("BUTTON2")
            drainTimers()

            -- Now hold the button and clear.
            rightDownFlag = true
            env.clearOverrides()
            -- The full wipe must not happen mid-hold.
            assert_eq(#recorded.clearOverrideBindings, 0)
            -- Draining timers while still held does not release it either.
            drainTimers()
            assert_eq(#recorded.clearOverrideBindings, 0)
            assert_eq(#recorded.setOverrideBinding, 0)

            -- Release for real: the deferred clear notices it this same frame.
            rightDownFlag = false
            drainTimers()
            assert_eq(#recorded.clearOverrideBindings, 0)
            -- The deferred path wrote the BUTTON2 removal itself, on the owner.
            assert_eq(#recorded.setOverrideBinding, 1)
            assert_eq(recorded.setOverrideBinding[1].frame, ownerFrame)
            assert_eq(recorded.setOverrideBinding[1].isPriority, false)
            assert_eq(recorded.setOverrideBinding[1].key, "BUTTON2")
            assert_eq(recorded.setOverrideBinding[1].action, nil)

            -- With the client reporting a stuck mouselook, the stop runs too.
            looking = true
            env.overrideCast("BUTTON2")
            drainTimers()
            rightDownFlag = true
            env.clearOverrides()
            rightDownFlag = false
            drainTimers()
            assert_eq(#recorded.mouselookStop, 1)
        end)
    end,

    -- 5c. A plain clear while the button is up wipes everything and stops a
    -- stuck mouselook straight away, since there is no held press to protect.
    -- With the client not mouselooking, no stop call is made.
    mouselook_stop_runs_when_looking_is_stuck_after_a_plain_clear = function(_, assert_eq)
        withClient(function()
            local recorded = {
                clearOverrideBindings = {},
                mouselookStop = {},
            }
            local looking = true
            _G.IsMouseButtonDown = function(button)
                if button == "RightButton" then return false end
                return false
            end
            _G.IsMouselooking = function() return looking end
            _G.MouselookStop = function()
                table.insert(recorded.mouselookStop, true)
            end
            _G.SetOverrideBindingSpell = function() end
            _G.ClearOverrideBindings = function(frame)
                table.insert(recorded.clearOverrideBindings, { frame = frame })
            end

            local ownerFrame = fakeFrame()
            local fish = {}
            loadAll(fish)
            local frames = {
                keyButton = fakeFrame(),
                lureButton = fakeFrame(),
                owner = ownerFrame,
            }
            local env = fish.Env.Build(frames)

            -- BUTTON2 set while up, then a plain clear with a stuck mouselook:
            -- the full wipe runs once and the stop unwedges the camera once.
            env.overrideCast("BUTTON2")
            env.clearOverrides()
            assert_eq(#recorded.clearOverrideBindings, 1)
            assert_eq(recorded.clearOverrideBindings[1].frame, ownerFrame)
            assert_eq(#recorded.mouselookStop, 1)

            -- Not mouselooking: no stop call on another plain clear.
            looking = false
            env.overrideCast("BUTTON2")
            env.clearOverrides()
            assert_eq(#recorded.clearOverrideBindings, 2)
            assert_eq(#recorded.mouselookStop, 1)
        end)
    end,

    -- 5d. Even with a stuck mouselook the stop never runs while the right
    -- button is held: interrupting mid-press is what recreates the stuck state.
    -- It waits for the release together with the deferred BUTTON2 clear.
    mouselook_stop_never_runs_while_the_button_is_down = function(_, assert_eq)
        withClient(function()
            local recorded = { mouselookStop = {} }
            local timerQueue = {}
            local rightDownFlag = false
            _G.IsMouseButtonDown = function(button)
                if button == "RightButton" then return rightDownFlag end
                return false
            end
            _G.IsMouselooking = function() return true end
            _G.MouselookStop = function()
                table.insert(recorded.mouselookStop, true)
            end
            _G.C_Timer = {
                After = function(_, fn)
                    table.insert(timerQueue, fn)
                end,
            }
            _G.SetOverrideBinding = function() end
            _G.SetOverrideBindingSpell = function() end
            _G.ClearOverrideBindings = function() end

            local ownerFrame = fakeFrame()
            local fish = {}
            loadAll(fish)
            local frames = {
                keyButton = fakeFrame(),
                lureButton = fakeFrame(),
                owner = ownerFrame,
            }
            local env = fish.Env.Build(frames)

            -- One frame drains one callback; a held wait re-queues itself, so
            -- draining to empty would never settle.
            local function drainTimers()
                local batch = timerQueue
                timerQueue = {}
                for _, fn in ipairs(batch) do
                    fn()
                end
            end

            env.overrideCast("BUTTON2")
            rightDownFlag = true
            env.clearOverrides()
            drainTimers()
            -- Still held: no stop, whatever the mouselook flag says.
            assert_eq(#recorded.mouselookStop, 0)
        end)
    end,

    -- 7. setKeyButton sets macro type and text; setting nil clears both.
    env_set_key_button_macro = function(_, assert_eq)
        withClient(function()
            local keyButton = fakeFrame()
            local lureButton = fakeFrame()
            local owner = fakeFrame()

            local fish = {}
            loadAll(fish)

            local frames = {
                keyButton = keyButton,
                lureButton = lureButton,
                owner = owner,
            }
            local env = fish.Env.Build(frames)

            -- Set a macro.
            env.setKeyButton("/cast [nocombat] Fishing")
            assert_eq(keyButton.attrs["type"], "macro")
            assert_eq(keyButton.attrs["macrotext"], "/cast [nocombat] Fishing")

            -- Clear it.
            env.setKeyButton(nil)
            assert_eq(keyButton.attrs["type"], nil)
            assert_eq(keyButton.attrs["macrotext"], nil)
        end)
    end,

    -- 7b. setEquipButton sets macro type and text on the equip button; setting
    -- nil clears both, same shape as the key button writer.
    env_set_equip_button_macro = function(_, assert_eq)
        withClient(function()
            local keyButton = fakeFrame()
            local lureButton = fakeFrame()
            local equipButton = fakeFrame()
            local owner = fakeFrame()

            local fish = {}
            loadAll(fish)

            local frames = {
                keyButton = keyButton,
                lureButton = lureButton,
                equipButton = equipButton,
                owner = owner,
            }
            local env = fish.Env.Build(frames)

            -- Set a macro.
            env.setEquipButton("/equip [nocombat] item:6256")
            assert_eq(equipButton.attrs["type"], "macro")
            assert_eq(equipButton.attrs["macrotext"], "/equip [nocombat] item:6256")

            -- Clear it.
            env.setEquipButton(nil)
            assert_eq(equipButton.attrs["type"], nil)
            assert_eq(equipButton.attrs["macrotext"], nil)
        end)
    end,

    -- 7c. The item icon reader: C_Item.GetItemIconByID is preferred when the
    -- table and the function exist, the older global GetItemIcon is the
    -- fallback, and anything that is not a number or a non-empty string is
    -- nil, so unknown items never point the window at a missing texture.
    env_item_icon = function(_, assert_eq)
        withClient(function()
            local fish = {}
            loadAll(fish)

            local frames = {
                keyButton = fakeFrame(),
                lureButton = fakeFrame(),
                equipButton = fakeFrame(),
                owner = fakeFrame(),
            }
            local env = fish.Env.Build(frames)

            -- (a) The cached lookup is preferred when both exist.
            put("C_Item", { GetItemIconByID = function(id) return "icon_" .. id end })
            put("GetItemIcon", function(id) return "fallback_" .. id end)
            assert_eq(env.itemIcon(6256), "icon_6256")

            -- (b) Without the cached lookup the older global answers.
            put("C_Item", nil)
            put("GetItemIcon", function(id) return "fallback_" .. id end)
            assert_eq(env.itemIcon(6530), "fallback_6530")

            -- (c) A result that is not a number or a non-empty string is nil.
            put("GetItemIcon", function() return nil end)
            assert_eq(env.itemIcon(1), nil)
            put("GetItemIcon", function() return true end)
            assert_eq(env.itemIcon(1), nil)
            put("GetItemIcon", function() return "" end)
            assert_eq(env.itemIcon(1), nil)
            put("GetItemIcon", function() return 134 end)
            assert_eq(env.itemIcon(1), 134)

            -- (d) With neither global at all the answer is nil, never an error.
            put("GetItemIcon", nil)
            put("C_Item", nil)
            assert_eq(env.itemIcon(6256), nil)
        end)
        restoreAll()
    end,

    -- 6. isDead reads the player's death or ghost state through the built env:
    --    UnitIsDeadOrGhost reporting true gives true, false gives false, a
    --    throwing stub gives false (pcall catches it), and a client with no
    --    such global answers false too.
    env_is_dead = function(_, assert_eq)
        withClient(function()
            local fish = {}
            loadAll(fish)

            local frames = {
                keyButton = fakeFrame(),
                lureButton = fakeFrame(),
                owner = fakeFrame(),
            }
            local env = fish.Env.Build(frames)

            -- (a) The player is dead or a ghost: true.
            _G.UnitIsDeadOrGhost = function(unit)
                return true
            end
            assert_eq(env.isDead("player"), true)
            assert_eq(env.isDead(), true)

            -- (b) Alive: false.
            _G.UnitIsDeadOrGhost = function(unit)
                return false
            end
            assert_eq(env.isDead("player"), false)

            -- (c) Stub throws: pcall catches it, answer is false.
            _G.UnitIsDeadOrGhost = function(unit)
                error("stub boom")
            end
            assert_eq(env.isDead("player"), false)

            -- (d) No stub at all: false.
            _G.UnitIsDeadOrGhost = nil
            assert_eq(env.isDead("player"), false)
        end)
    end,

    -- 5e. A left-button camera drag is not the addon's to stop: a clear with a
    -- stuck mouselook and LeftButton held down leaves the camera alone, while
    -- the same clear with the button up stops it once.
    mouselook_heal_leaves_a_left_button_drag_alone = function(_, assert_eq)
        withClient(function()
            local recorded = { mouselookStop = {} }
            local looking = true
            local leftDownFlag = false
            _G.IsMouseButtonDown = function(button)
                if button == "LeftButton" then return leftDownFlag end
                return false
            end
            _G.IsMouselooking = function() return looking end
            _G.MouselookStop = function()
                table.insert(recorded.mouselookStop, true)
            end
            _G.SetOverrideBindingSpell = function() end
            _G.ClearOverrideBindings = function() end

            local ownerFrame = fakeFrame()
            local fish = {}
            loadAll(fish)
            local frames = {
                keyButton = fakeFrame(),
                lureButton = fakeFrame(),
                owner = ownerFrame,
            }
            local env = fish.Env.Build(frames)

            -- The drag is held: set and clear, but the stop stays out of it.
            leftDownFlag = true
            env.overrideCast("BUTTON2")
            env.clearOverrides()
            assert_eq(#recorded.mouselookStop, 0)

            -- Positive control with the same setup: no left button, the stop
            -- runs exactly once.
            leftDownFlag = false
            env.overrideCast("BUTTON2")
            env.clearOverrides()
            assert_eq(#recorded.mouselookStop, 1)
        end)
    end,

    -- 5f. A throwing SetOverrideBindingSpell makes the BUTTON2 set report false
    -- and leaves no flag behind, so a later clear runs the plain path with no
    -- mouselook stop even while the client looks stuck.
    cast_override_on_button2_reports_a_failed_call = function(_, assert_eq)
        withClient(function()
            local recorded = { mouselookStop = {} }
            _G.IsMouseButtonDown = function() return false end
            _G.IsMouselooking = function() return true end
            _G.MouselookStop = function()
                table.insert(recorded.mouselookStop, true)
            end
            _G.SetOverrideBindingSpell = function()
                error("binding API boom")
            end
            _G.ClearOverrideBindings = function() end

            local ownerFrame = fakeFrame()
            local fish = {}
            loadAll(fish)
            local frames = {
                keyButton = fakeFrame(),
                lureButton = fakeFrame(),
                owner = ownerFrame,
            }
            local env = fish.Env.Build(frames)

            -- The failed set reports false.
            assert_eq(env.overrideCast("BUTTON2"), false)

            -- The flag never flipped, so the clear takes the plain path: the
            -- stuck look is untouched by any stop call.
            env.clearOverrides()
            assert_eq(#recorded.mouselookStop, 0)
        end)
    end,

    -- 8. The mouse-over check sees a unit at "mouseover" or a shown tooltip,
    -- and answers false when neither is there or the globals are gone entirely.
    env_mouse_over_sees_a_unit_or_a_shown_tooltip = function(_, assert_eq)
        withClient(function()
            local fish = {}
            loadAll(fish)

            local frames = {
                keyButton = fakeFrame(),
                lureButton = fakeFrame(),
                owner = fakeFrame(),
            }
            local env = fish.Env.Build(frames)

            -- (a) A unit exists under the pointer.
            _G.UnitExists = function(unit)
                return unit == "mouseover"
            end
            assert_eq(env.mouseOver(), true)

            -- (b) No unit, but the game tooltip is shown.
            _G.UnitExists = function(unit) return false end
            _G.GameTooltip = {
                IsShown = function() return true end,
            }
            assert_eq(env.mouseOver(), true)

            -- (c) Neither a unit nor a shown tooltip.
            _G.GameTooltip = {
                IsShown = function() return false end,
            }
            assert_eq(env.mouseOver(), false)

            -- (d) No globals at all: false, never an error.
            _G.UnitExists = nil
            _G.GameTooltip = nil
            assert_eq(env.mouseOver(), false)
        end)
    end,

    -- The lure enchant read for the breakdown line: the second return of the
    -- client call is the time left in milliseconds and the fourth is the
    -- enchant id, so both come back when the main hand really carries one.
    -- Everything else (no enchant, a throwing stub, no global) answers nil.
    lure_info_reads_enchant_id_and_time = function(_, assert_eq)
        withClient(function()
            local fish = {}
            loadAll(fish)

            local frames = {
                keyButton = fakeFrame(),
                lureButton = fakeFrame(),
                owner = fakeFrame(),
            }
            local env = fish.Env.Build(frames)

            -- (a) A live enchant: id and milliseconds both come back.
            _G.GetWeaponEnchantInfo = function()
                return true, 540000, 0, 263
            end
            local enchantID, expirationMs = env.lureInfo()
            assert_eq(enchantID, 263)
            assert_eq(expirationMs, 540000)

            -- (b) No enchant on the main hand: nil.
            _G.GetWeaponEnchantInfo = function()
                return false
            end
            enchantID, expirationMs = env.lureInfo()
            assert_eq(enchantID, nil)
            assert_eq(expirationMs, nil)

            -- (c) Stub throws: pcall catches it, answer is nil.
            _G.GetWeaponEnchantInfo = function()
                error("stub boom")
            end
            enchantID, expirationMs = env.lureInfo()
            assert_eq(enchantID, nil)
            assert_eq(expirationMs, nil)

            -- (d) No global at all: nil.
            _G.GetWeaponEnchantInfo = nil
            enchantID, expirationMs = env.lureInfo()
            assert_eq(enchantID, nil)
            assert_eq(expirationMs, nil)
        end)
    end,

    -- 1b. All three secure buttons register for both click edges (AnyUp and
    -- AnyDown): with ActionButtonUseKeyDown on, the secure handler acts on key
    -- down, so a button registered for "AnyUp" alone never fires from a key
    -- binding. The template picks the edge the setting asks for; mouse clicks
    -- still act on release. Exactly one RegisterForClicks call per button
    -- carries them.
    env_secure_buttons_register_for_both_click_edges = function(_, assert_eq)
        withClient(function()
            local created = {}

            _G.CreateFrame = function(kind, name, parent, template)
                local frame = fakeFrame()
                table.insert(created, { kind = kind, name = name, template = template })
                return frame
            end
            _G.UIParent = fakeFrame()
            _G.WorldFrame = fakeFrame()

            local fish = {}
            loadAll(fish)

            local frames = fish.Env.CreateFrames()

            -- Each button has exactly one RegisterForClicks call whose recorded
            -- arguments are "AnyUp" at index 1 and "AnyDown" at index 2.
            local function findRegistration(button)
                local found = nil
                local count = 0
                for _, entry in ipairs(button.calls) do
                    if entry.method == "RegisterForClicks" then
                        count = count + 1
                        found = entry
                    end
                end
                return count, found
            end

            local keyCount, keyCall = findRegistration(frames.keyButton)
            assert_eq(keyCount, 1)
            assert_eq(type(keyCall), "table")
            assert_eq(keyCall[1], "AnyUp")
            assert_eq(keyCall[2], "AnyDown")

            local lureCount, lureCall = findRegistration(frames.lureButton)
            assert_eq(lureCount, 1)
            assert_eq(type(lureCall), "table")
            assert_eq(lureCall[1], "AnyUp")
            assert_eq(lureCall[2], "AnyDown")

            local equipCount, equipCall = findRegistration(frames.equipButton)
            assert_eq(equipCount, 1)
            assert_eq(type(equipCall), "table")
            assert_eq(equipCall[1], "AnyUp")
            assert_eq(equipCall[2], "AnyDown")
        end)
    end,

    -- Final: stubs are restored after every test. We capture the original
    -- CreateFrame before any test runs, then check it is still there after.
    stubs_are_restored = function(_, assert_eq)
        -- At the moment this file loads, _G.CreateFrame is whatever the runner
        -- left behind. Run one quick withClient that touches it, then verify.
        local before = _G.CreateFrame
        withClient(function()
            _G.CreateFrame = function() return fakeFrame() end
            -- Touch it so we know the stub is live.
            local f = _G.CreateFrame("Button")
            assert_eq(type(f), "table")
        end)
        assert_eq(_G.CreateFrame, before)
    end,
}