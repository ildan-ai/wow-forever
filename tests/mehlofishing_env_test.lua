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
        "C_Item", "UnitIsDeadOrGhost",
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
    -- 1. Frames are built correctly: two secure buttons and one state-driven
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
            assert_eq(type(frames.owner), "table")

            -- Three frames created: key button, lure button, owner.
            assert_eq(#created, 3)

            -- First two are Button/MehloFishingKey and Button/MehloFishingLure
            -- with SecureActionButtonTemplate.
            assert_eq(created[1].kind, "Button")
            assert_eq(created[1].name, "MehloFishingKey")
            assert_eq(created[1].template, "SecureActionButtonTemplate")
            assert_eq(created[2].kind, "Button")
            assert_eq(created[2].name, "MehloFishingLure")
            assert_eq(created[2].template, "SecureActionButtonTemplate")

            -- Third is Frame/MehloFishingOwner with SecureHandlerStateTemplate.
            assert_eq(created[3].kind, "Frame")
            assert_eq(created[3].name, "MehloFishingOwner")
            assert_eq(created[3].template, "SecureHandlerStateTemplate")

            -- Owner has the _onstate-combat attribute.
            assert_eq(
                frames.owner.attrs["_onstate-combat"],
                'if newstate == \"1\" then self:ClearBindings() end'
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