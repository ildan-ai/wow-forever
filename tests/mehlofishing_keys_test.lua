local ns = ...

-- The Keys state machine and the Cvars it syncs, loaded into one fresh
-- namespace the way the addon loads them in play: Data first (Pick, Cvars and
-- Keys all read its tables), then Pick, then Cvars, then Keys.
local fish = {}
local dataChunk = loadfile("MehloFishing/Data.lua")
assert(dataChunk, "cannot load MehloFishing/Data.lua")
dataChunk("MehloFishing", fish)
assert(type(fish.Data) == "table", "Data.lua did not define ns.Data")

local pickChunk = loadfile("MehloFishing/Pick.lua")
assert(pickChunk, "cannot load MehloFishing/Pick.lua")
pickChunk("MehloFishing", fish)
assert(type(fish.Pick) == "table", "Pick.lua did not define ns.Pick")

local cvarsChunk = loadfile("MehloFishing/Cvars.lua")
assert(cvarsChunk, "cannot load MehloFishing/Cvars.lua")
cvarsChunk("MehloFishing", fish)
assert(type(fish.Cvars) == "table", "Cvars.lua did not define ns.Cvars")

local keysChunk = loadfile("MehloFishing/Keys.lua")
assert(keysChunk, "cannot load MehloFishing/Keys.lua")
keysChunk("MehloFishing", fish)
assert(type(fish.Keys) == "table", "Keys.lua did not define ns.Keys")

local Keys = fish.Keys
local Cvars = fish.Cvars
local Data = fish.Data

-- The original cvar values every fake world starts with. The desired values
-- while the pole is worn live in Data.SOFT_TARGET and Data.SPLASH; these four
-- are what the game reports before the addon ever touches them.
local ORIGINAL_CVARS = {
    SoftTargetInteract = "1",
    Sound_SFXVolume = "0.5",
    Sound_MusicVolume = "0.4",
    Sound_AmbienceVolume = "0.6",
}

-- Build one fake session: a saved database, a mutable world the env reads and
-- writes, and the env itself implementing the full contract documented at the
-- top of MehloFishing/Keys.lua. opts may carry a db to reuse (a session that
-- ends and a fresh one that continues with the same save) and a flags table
-- with mouseoverExists for the right-click tests.
local function newWorld(opts)
    opts = opts or {}
    local db = fish.Data.EnsureDB(opts.db)

    local world = {
        combat = false,
        cvars = {
            SoftTargetInteract = "1",
            Sound_SFXVolume = "0.5",
            Sound_MusicVolume = "0.4",
            Sound_AmbienceVolume = "0.6",
        },
        keys = { "F9" },
        bags = {},
        equipped = nil,
        channeling = false,
        dead = false,
        soft = "",
        enchanted = false,
        names = {},
        keyButton = "unset",
        lureButton = "unset",
        equipButton = "unset",
        clears = 0,
        interact = nil,
        cast = nil,
        rightDown = false,
        -- One entry per afterRelease call: the arm callback waiting for the
        -- right button to come up. The fake never runs it by itself.
        releaseQueue = {},
        -- One entry per setCVar call: the name, the value written, and the
        -- restore value saved before that call. restoreAtCall is read at the
        -- moment of the call, so later changes to db.restore do not rewrite it.
        sets = {},
        -- One entry per env.after call: the function the client would run when
        -- the window expires.
        timers = {},
        -- Every mutating env call by name, in order.
        log = {},
        flags = {
            mouseoverExists = opts.mouseoverExists or false,
        },
        -- Flipped by the tests between click and release: what env.mouseOver
        -- currently reports as under the pointer.
        mouseoverNow = false,
    }

    local env = {}

    function env.inCombat()
        return world.combat
    end

    function env.bagCounts()
        return world.bags
    end

    function env.equippedID()
        return world.equipped
    end

    function env.channeling()
        return world.channeling
    end

    -- Whether the player is dead or a ghost. Missing means alive: a nil answer
    -- never reads as dead.
    function env.isDead()
        return world.dead == true
    end

    function env.softTargetName()
        return world.soft
    end

    function env.mainHandEnchanted()
        return world.enchanted
    end

    function env.fishKeys()
        return world.keys
    end

    function env.itemName(id)
        return world.names[id]
    end

    function env.itemIcon(id)
        return world.icons and world.icons[id]
    end

    function env.getCVar(name)
        return world.cvars[name]
    end

    function env.setCVar(name, value)
        world.log[#world.log + 1] = "setCVar"
        -- The restore value the Cvars module would have saved by now, read at
        -- the moment of the call, before this change lands.
        local restoreAtCall = db.restore and db.restore[name] or nil
        world.sets[#world.sets + 1] = { name = name, value = value, restoreAtCall = restoreAtCall }
        world.cvars[name] = value
    end

    function env.clearOverrides()
        world.log[#world.log + 1] = "clear"
        world.clears = world.clears + 1
        world.keyButton = "unset"
        world.lureButton = "unset"
        world.equipButton = "unset"
        world.interact = nil
        world.cast = nil
    end

    function env.setKeyButton(button)
        world.log[#world.log + 1] = "key"
        world.keyButton = button
    end

    function env.setLureButton(button)
        world.log[#world.log + 1] = "lure"
        world.lureButton = button
    end

    function env.setEquipButton(text)
        world.log[#world.log + 1] = "equip"
        world.equipButton = text
    end

    function env.overrideInteract(buttons)
        world.log[#world.log + 1] = "interact"
        world.interact = buttons
    end

    function env.overrideCast(button)
        -- A BUTTON2 binding is refused while the right button is physically
        -- down: the press has gone to the game, and binding now would aim the
        -- upcoming release at this cast. Record the refusal attempt instead.
        if button == "BUTTON2" and world.rightDown then
            world.castWhileDown = true
            return false
        end
        world.log[#world.log + 1] = "cast"
        world.cast = button
        return true
    end

    function env.rightDown()
        return world.rightDown
    end

    function env.afterRelease(fn)
        world.releaseQueue[#world.releaseQueue + 1] = fn
    end

    -- The queued arms, run in order as "the right button came up".
    function world.release()
        local q = world.releaseQueue
        world.releaseQueue = {}
        for _, fn in ipairs(q) do
            fn()
        end
    end

    function env.after(seconds, fn)
        world.timers[#world.timers + 1] = fn
        return #world.timers
    end

    -- What the environment sees under the mouse; the tests flip it between the
    -- click and the release to play "the pointer moved onto something".
    function env.mouseOver()
        return world.mouseoverNow == true
    end

    -- The queued window expirations, run in order. This is how a test plays
    -- "the double click window passed with no second click" and lets the fake
    -- world finish what an expired arm owes: disarm and re-evaluate.
    function world.runTimers()
        for index = 1, #world.timers do
            world.timers[index]()
        end
    end

    Keys.Init(env, db)
    return world, env, db
end

-- The four cvars back at their originals.
local function assertOriginalCvars(world, assert_eq)
    assert_eq(world.cvars.SoftTargetInteract, ORIGINAL_CVARS.SoftTargetInteract, "SoftTargetInteract restored")
    assert_eq(world.cvars.Sound_SFXVolume, ORIGINAL_CVARS.Sound_SFXVolume, "Sound_SFXVolume restored")
    assert_eq(world.cvars.Sound_MusicVolume, ORIGINAL_CVARS.Sound_MusicVolume, "Sound_MusicVolume restored")
    assert_eq(world.cvars.Sound_AmbienceVolume, ORIGINAL_CVARS.Sound_AmbienceVolume, "Sound_AmbienceVolume restored")
end

-- A copy of a table's entries, for carrying changed cvars from one world to
-- the next when a session continues.
local function copyTable(src)
    local dst = {}
    for key, value in pairs(src) do
        dst[key] = value
    end
    return dst
end

-- A world built on top of an existing save, carrying the cvars of a previous
-- world: this is how a reload continues a session. The db is passed straight
-- through EnsureDB, which keeps it (and its restore table) as is.
local function newContinuationWorld(previous, opts)
    opts = opts or {}
    local world, env, db = newWorld({ db = opts.db })
    world.cvars = copyTable(previous.cvars)
    if opts.cvars ~= nil then
        world.cvars = copyTable(opts.cvars)
    end
    world.equipped = opts.equipped
    return world, env, db
end

-- The states the second click has to answer for, built in a fresh world
-- per case. Every state is evaluated first, so the published action the
-- machine sees is the one it was left with.
local CLICK_STATES = {
    { name = "no pole", setup = function(world) end },
    {
        name = "pole in bags",
        setup = function(world)
            world.bags = { [6256] = 1 }
        end,
    },
    {
        name = "pole worn idle",
        setup = function(world)
            world.equipped = 6256
        end,
    },
    {
        name = "pole worn channeling with bobber targeted",
        setup = function(world)
            world.equipped = 6256
            world.channeling = true
            world.soft = "Fishing Bobber"
        end,
    },
    {
        name = "pole worn channeling with a non-bobber target",
        setup = function(world)
            world.equipped = 6256
            world.channeling = true
            world.soft = "Innkeeper"
        end,
    },
    {
        name = "oneKey setting off",
        setup = function(world, db)
            db.settings.oneKey = false
            world.bags = { [6256] = 1 }
        end,
    },
    {
        name = "in combat",
        setup = function(world)
            world.combat = true
            world.equipped = 6256
        end,
    },
}

-- What the machine recorded after a click, mapped onto what the fish key
-- would have done: a cast override reads "cast", an interact override
-- whose buttons are exactly { "BUTTON2" } reads "loot", anything else or
-- nothing at all reads nil.
local function armedActionFromWorld(world)
    if world.cast == "BUTTON2" then
        return "cast"
    end
    if type(world.interact) == "table" and #world.interact == 1
        and world.interact[1] == "BUTTON2" then
        return "loot"
    end
    return nil
end

return {
    -- 1. Pole in bags, none worn: the key equips the best pole.
    equip_when_pole_in_bags = function(_, assert_eq)
        local world, _, _ = newWorld()
        world.bags = { [6256] = 1 }
        Keys.Evaluate()
        assert_eq(world.keyButton, "/equip [nocombat] item:6256")
        assert_eq(world.clears, 1)
        assert_eq(Keys.GetView().action, "equip")
    end,

    -- 2. Pole worn, bobber not out: the key casts Fishing.
    cast_when_pole_worn = function(_, assert_eq)
        local world, _, _ = newWorld()
        world.equipped = 6256
        Keys.Evaluate()
        assert_eq(world.keyButton, "/cast [nocombat] Fishing")
        assert_eq(Keys.GetView().action, "cast")
    end,

    -- 3. Bobber out and targeted: the key becomes Interact With Target.
    loot_when_bobber_out = function(_, assert_eq)
        local world, _, _ = newWorld()
        world.equipped = 6256
        world.channeling = true
        world.soft = "Fishing Bobber"
        Keys.Evaluate()
        assert_eq(world.keyButton, nil)
        assert_eq(type(world.interact), "table")
        assert_eq(world.interact[1], "F9")
        assert_eq(Keys.GetView().action, "loot")
    end,

    -- 4. Bobber out but the target is something else: wait, do not loot.
    loot_waits_when_target_is_not_the_bobber = function(_, assert_eq)
        local world, _, _ = newWorld()
        world.equipped = 6256
        world.channeling = true
        world.soft = "Innkeeper"
        Keys.Evaluate()
        assert_eq(world.interact, nil)
        assert_eq(Keys.GetView().action, "wait")
        assert_eq(world.keyButton, nil)
    end,

    -- 5. Channeling but the client cannot name the target: still loot.
    loot_when_client_cannot_name_the_target = function(_, assert_eq)
        local world, _, _ = newWorld()
        world.equipped = 6256
        world.channeling = true
        world.soft = nil
        Keys.Evaluate()
        assert_eq(Keys.GetView().action, "loot")
        assert_eq(world.interact[1], "F9")
    end,

    -- 6. In combat nothing moves; the owed refresh runs at combat end.
    nothing_changes_in_combat = function(_, assert_eq)
        local world, _, db = newWorld()
        world.combat = true
        world.bags = { [6256] = 1 }
        Keys.Evaluate()
        assert_eq(#world.log, 0)
        assert_eq(Keys.pending, true)
        assert_eq(db.restore, nil)

        world.combat = false
        Keys.OnCombatEnd()
        assert_eq(world.keyButton, "/equip [nocombat] item:6256")
        assert_eq(Keys.pending, false)
    end,

    -- 7. One-key setting off: the key does nothing even with a pole in bags.
    setting_off_does_nothing = function(_, assert_eq)
        local world, _, db = newWorld()
        db.settings.oneKey = false
        world.bags = { [6256] = 1 }
        Keys.Evaluate()
        assert_eq(world.keyButton, nil)
        assert_eq(Keys.GetView().action, "none")
    end,

    -- 8. CVar originals are saved before the first change: the saved value is
    -- the untouched one, and every SoftTargetInteract entry in the recorded
    -- calls saw the original as its restoreAtCall.
    cvars_saved_before_they_change = function(_, assert_eq)
        local world, _, db = newWorld()
        world.equipped = 6256
        world.channeling = true
        Keys.Evaluate()
        assert_eq(world.cvars.SoftTargetInteract, "3")
        assert_eq(db.restore.SoftTargetInteract, "1")
        assert_eq(db.restore.Sound_SFXVolume, "0.5")
        for _, entry in ipairs(world.sets) do
            if entry.name == "SoftTargetInteract" then
                assert_eq(entry.restoreAtCall, "1", "SoftTargetInteract original saved before the change")
            end
        end
    end,

    -- 9. Pole comes off: every cvar goes back to what it was and the restore
    -- record is dropped.
    cvars_restored_when_pole_comes_off = function(_, assert_eq)
        local world, _, db = newWorld()
        world.equipped = 6256
        world.channeling = true
        Keys.Evaluate()
        assert_eq(world.cvars.SoftTargetInteract, "3")
        world.equipped = nil
        Keys.Evaluate()
        assertOriginalCvars(world, assert_eq)
        assert_eq(db.restore, nil)
    end,

    -- 27. A dead player or a ghost is not fishing: no pole counts as worn, the
    -- key does nothing, and the CVars go back to the player's originals, so
    -- nothing stays changed while dead. Alive again, the next evaluation
    -- behaves exactly as before death.
    dead_player_gets_the_originals_back_and_no_action = function(_, assert_eq)
        local world, _, db = newWorld()
        world.equipped = 6256
        world.channeling = true
        Keys.Evaluate()
        assert_eq(world.cvars.SoftTargetInteract, "3", "changed while alive with the pole on")

        -- Dead (or a ghost): treated as not fishing, nothing stays changed.
        world.dead = true
        Keys.Evaluate()
        assert_eq(world.cvars.SoftTargetInteract, "1", "SoftTargetInteract back at its original")
        assert_eq(world.cvars.Sound_SFXVolume, "0.5", "Sound_SFXVolume back at its original")
        assert_eq(world.cvars.Sound_MusicVolume, "0.4", "Sound_MusicVolume back at its original")
        assert_eq(world.cvars.Sound_AmbienceVolume, "0.6", "Sound_AmbienceVolume back at its original")
        assert_eq(db.restore, nil, "no restore record left while dead")
        assert_eq(Keys.GetView().action, "none")
        assert_eq(Keys.GetView().poleWorn, false)
        assert_eq(world.keyButton, nil)

        -- Alive again: the very next evaluation carries on as before death.
        world.dead = false
        Keys.Evaluate()
        assert_eq(world.cvars.SoftTargetInteract, "3", "changed again once alive")
        assert_eq(Keys.GetView().action, "wait")
        assert_eq(Keys.GetView().poleWorn, true)
    end,

    -- 29. Dead with a spare pole in the bags: the key must do nothing at all,
    -- not equip the spare. NextAction alone would answer "equip".
    dead_player_with_a_spare_pole_gets_no_equip_action = function(_, assert_eq)
        local world, _, _ = newWorld()
        world.dead = true
        world.equipped = 6256
        world.bags = { [6365] = 1 }
        Keys.Evaluate()
        assert_eq(world.keyButton, nil)
        assert_eq(Keys.GetView().action, "none")
    end,

    -- 28. The published poleID names the pole that is actually being worn,
    -- which is what labels the bar; without a worn pole it falls back to the
    -- best pole carried in the bags.
    view_pole_id_is_the_worn_pole_when_one_is_worn = function(_, assert_eq)
        do
            local world, _, _ = newWorld()
            world.equipped = 6256
            world.bags = { [6365] = 1 }
            Keys.Evaluate()
            assert_eq(Keys.GetView().poleID, 6256, "the worn pole is named, not the best bag pole")
        end
        do
            local world, _, _ = newWorld()
            world.equipped = nil
            world.bags = { [6365] = 1 }
            Keys.Evaluate()
            assert_eq(Keys.GetView().poleID, 6365, "nothing worn: the best bag pole")
        end
    end,

    -- 10. Session ends with the pole on and a new session starts with the
    -- same save: the changed values are still restored to the originals.
    cvars_restored_on_next_login_after_a_session_ended_changed = function(_, assert_eq)
        local worldA, _, dbA = newWorld()
        worldA.equipped = 6256
        worldA.channeling = true
        Keys.Evaluate()
        assert_eq(worldA.cvars.SoftTargetInteract, "3")
        local saved = dbA
        assert_eq(saved.restore ~= nil, true)

        -- World B: a fresh machine, the same save, the cvars as world A left
        -- them (still changed), no pole worn this time.
        local worldB, _, dbB = newContinuationWorld(worldA, { db = saved })
        assert_eq(dbB, saved)
        Keys.Evaluate()
        assert_eq(saved.restore, nil)
        assertOriginalCvars(worldB, assert_eq)
    end,

    -- 11. Reload with the pole still on: the new session must keep the
    -- player's originals, not the changed values, and still restore when the
    -- pole eventually comes off.
    reload_with_pole_still_on_keeps_the_players_originals = function(_, assert_eq)
        local worldA, _, dbA = newWorld()
        worldA.equipped = 6256
        worldA.channeling = true
        Keys.Evaluate()
        assert_eq(worldA.cvars.SoftTargetInteract, "3")

        local worldB, _, _ = newContinuationWorld(worldA, { db = dbA, equipped = 6256 })
        worldB.channeling = true
        Keys.Evaluate()
        -- The save still holds the untouched originals, never the changed "3".
        assert_eq(dbA.restore.SoftTargetInteract, "1")
        assert_eq(dbA.restore.Sound_SFXVolume, "0.5")
        assert_eq(worldB.cvars.SoftTargetInteract, "3")

        worldB.equipped = nil
        Keys.Evaluate()
        assertOriginalCvars(worldB, assert_eq)
        assert_eq(dbA.restore, nil)
    end,

    -- 12. Splash off: only the soft target cvar is touched, sound stays.
    splash_setting_off_leaves_sound_alone = function(_, assert_eq)
        local world, _, db = newWorld()
        db.settings.splash = false
        world.equipped = 6256
        world.channeling = true
        Keys.Evaluate()
        assert_eq(world.cvars.Sound_SFXVolume, "0.5")
        assert_eq(world.cvars.SoftTargetInteract, "3")
    end,

    -- 13. Splash switched off while fishing: the sound cvars go back, the
    -- soft target cvar stays where it is.
    turning_splash_off_while_fishing_restores_sound = function(_, assert_eq)
        local world, _, db = newWorld()
        world.equipped = 6256
        world.channeling = true
        Keys.Evaluate()
        assert_eq(world.cvars.Sound_SFXVolume, "1")

        db.settings.splash = false
        Keys.Evaluate()
        assert_eq(world.cvars.Sound_SFXVolume, "0.5")
        assert_eq(world.cvars.Sound_MusicVolume, "0.4")
        assert_eq(world.cvars.Sound_AmbienceVolume, "0.6")
        assert_eq(world.cvars.SoftTargetInteract, "3")
    end,

    -- 14. A cvar the client will not read as a string is never changed and
    -- never recorded.
    cvar_unreadable_is_not_changed = function(_, assert_eq)
        local world, _, db = newWorld()
        world.cvars.SoftTargetInteract = nil
        world.equipped = 6256
        Keys.Evaluate()
        assert_eq(world.cvars.SoftTargetInteract, nil)
        assert_eq(db.restore.SoftTargetInteract, nil)
        -- The readable ones still sync.
        assert_eq(world.cvars.Sound_SFXVolume, "1")
    end,

    -- 15. Pole worn, lure carried, no enchant: the lure button applies the
    -- enchant and casts in one macro.
    lure_button_when_a_lure_is_held_and_not_on = function(_, assert_eq)
        local world, _, _ = newWorld()
        world.equipped = 6256
        world.bags = { [6530] = 5 }
        world.names = { [6530] = "Nightcrawlers" }
        Keys.Evaluate()
        assert_eq(world.lureButton, "/use [nocombat] item:6530\n/use [nocombat] 16")
        assert_eq(Keys.GetView().lureName, "Nightcrawlers")
        assert_eq(Keys.GetView().lureCount, 5)
    end,

    -- 16. No lure button when the enchant already sits on the pole, nor when
    -- the client cannot name the lure.
    no_lure_button_when_one_is_on_or_name_unknown = function(_, assert_eq)
        local world, _, _ = newWorld()
        world.equipped = 6256
        world.bags = { [6530] = 5 }
        world.names = { [6530] = "Nightcrawlers" }
        world.enchanted = true
        Keys.Evaluate()
        assert_eq(world.lureButton, nil)

        world.enchanted = false
        world.names = {}
        Keys.Evaluate()
        assert_eq(world.lureButton, nil)
        assert_eq(Keys.GetView().lureID, nil)
    end,

    -- 17. No lure button without a pole worn.
    no_lure_button_when_pole_is_off = function(_, assert_eq)
        local world, _, _ = newWorld()
        world.bags = { [6256] = 1, [6530] = 5 }
        world.names = { [6530] = "Nightcrawlers" }
        world.equipped = nil
        Keys.Evaluate()
        assert_eq(world.lureButton, nil)
    end,

    -- 18. Trip counts only real catches and resets when the pole is re-worn;
    -- it does not carry over from an earlier wearing.
    trip_counts_and_resets = function(_, assert_eq)
        local world, _, _ = newWorld()
        world.equipped = 6256
        Keys.Evaluate()
        Keys.AddTrip(2)
        Keys.AddTrip(1)
        assert_eq(Keys.GetView().trip, 3)
        world.equipped = nil
        Keys.Evaluate()
        world.equipped = 6256
        Keys.Evaluate()
        assert_eq(Keys.GetView().trip, 0)
        Keys.AddTrip(0)
        Keys.AddTrip("x")
        assert_eq(Keys.GetView().trip, 0)
    end,

    -- 19. One broken listener cannot stop the others: the good one still sees
    -- the new view and Evaluate does not throw.
    listeners_are_called_and_errors_are_contained = function(_, assert_eq)
        local world, _, _ = newWorld()
        world.equipped = 6256
        local seen = nil
        Keys.OnChange(function(view)
            error("listener boom")
        end)
        Keys.OnChange(function(view)
            seen = view
        end)
        Keys.Evaluate()
        assert_eq(seen ~= nil, true)
        assert_eq(seen.action, "cast")
    end,

    -- 20. First right-click release arms; the window running out disarms and
    -- re-evaluates, which takes the cast override back off.
    double_right_click_arms_then_disarms = function(_, assert_eq)
        local world, _, _ = newWorld()
        world.equipped = 6256
        Keys.Evaluate()
        local clearsBefore = world.clears
        Keys.OnRightClickUp(false)
        -- The fake never releases by itself: the button must come up first.
        world.release()
        assert_eq(world.cast, "BUTTON2")
        assert_eq(Keys.armed, true)
        assert_eq(#world.timers, 1)
        world.timers[1]()
        assert_eq(Keys.armed, false)
        assert_eq(world.clears, clearsBefore + 1)
    end,

    -- 21. The first click never casts when any guard says no.
    double_right_click_never_arms_when_it_must_not = function(_, assert_eq)
        -- (a) no pole worn
        do
            local world, _, _ = newWorld()
            world.bags = { [6256] = 1 }
            Keys.Evaluate()
            Keys.OnRightClickUp(false)
            assert_eq(world.cast, nil)
        end
        -- (b) something under the mouse
        do
            local world, _, _ = newWorld()
            world.equipped = 6256
            Keys.Evaluate()
            Keys.OnRightClickUp(true)
            assert_eq(world.cast, nil)
        end
        -- (c) combat began after the evaluation
        do
            local world, _, _ = newWorld()
            world.equipped = 6256
            Keys.Evaluate()
            world.combat = true
            Keys.OnRightClickUp(false)
            assert_eq(world.cast, nil)
        end
        -- (d) the double click setting is off
        do
            local world, _, db = newWorld()
            db.settings.doubleClick = false
            world.equipped = 6256
            Keys.Evaluate()
            Keys.OnRightClickUp(false)
            assert_eq(world.cast, nil)
        end
        -- (e) the bobber is out: channeling now arms the fish key's loot
        -- action on the second click, so a cast override is never set.
        do
            local world, _, _ = newWorld()
            world.equipped = 6256
            world.channeling = true
            world.soft = "Fishing Bobber"
            Keys.Evaluate()
            Keys.OnRightClickUp(false)
            assert_eq(world.cast, nil)
        end
        -- (f) pole in the bags but not worn: the second click takes the equip
        -- action, which arms nothing and leaves no override of any kind.
        do
            local world, _, _ = newWorld()
            world.bags = { [6256] = 1 }
            Keys.Evaluate()
            Keys.OnRightClickUp(false)
            assert_eq(world.cast, nil)
            assert_eq(world.interact, nil)
            assert_eq(Keys.GetView().action, "equip")
        end
    end,

    -- 22. Only the second click counts: a first arm whose window expired is
    -- gone, and a timer from an earlier arm never disarms a later one.
    only_the_second_click_is_taken = function(_, assert_eq)
        local world, _, _ = newWorld()
        world.equipped = 6256
        Keys.Evaluate()
        Keys.OnRightClickUp(false)
        world.release()
        -- The first arm's window passes with no second click: disarm.
        world.timers[1]()
        assert_eq(Keys.armed, false)
        assert_eq(world.cast, nil)

        -- The second click arms again.
        Keys.OnRightClickUp(false)
        world.release()
        assert_eq(Keys.armed, true)
        assert_eq(#world.timers, 2)
        assert_eq(world.cast, "BUTTON2")

        -- A stale timer from the first arm must not touch the second one.
        world.timers[1]()
        assert_eq(Keys.armed, true)
    end,

    -- 24. Channeling with the bobber targeted is loot, not cast: the double
    -- right-click never overrides BUTTON2 in the loot state at all, so the
    -- game's own right-click keeps working on the bobber and the player's own
    -- interact binding stays untouched.
    double_right_click_in_the_loot_state_leaves_right_click_to_the_game = function(_, assert_eq)
        local world, _, _ = newWorld()
        world.equipped = 6256
        world.channeling = true
        world.soft = "Fishing Bobber"
        Keys.Evaluate()
        -- Evaluate's own loot pass left the fish key Interact With Target.
        assert_eq(type(world.interact), "table")
        assert_eq(world.interact[1], "F9")

        local logBefore = #world.log
        Keys.OnRightClickUp(false)
        world.release()

        -- The click changed nothing: no override call was made at all.
        assert_eq(#world.log, logBefore)
        assert_eq(world.cast, nil)
        -- The fish key still holds the player's own F9, never BUTTON2.
        assert_eq(world.interact[1], "F9")
    end,

    -- 25. Only the "cast" state arms anything on the second right-click:
    -- every other action, including loot, arms nothing at all.
    double_right_click_arms_the_cast_action_only = function(_, assert_eq)
        for _, case in ipairs(CLICK_STATES) do
            local world, _, db = newWorld()
            case.setup(world, db)
            Keys.Evaluate()

            local action = Keys.GetView().action
            Keys.OnRightClickUp(false)
            world.release()
            local armed = armedActionFromWorld(world)
            if action == "cast" then
                assert_eq(armed, "cast", case.name .. ": only cast arms")
            else
                assert_eq(armed, nil, case.name .. ": nothing is armed for action " .. tostring(action))
            end
        end
    end,

    -- 26. A single right-click changes nothing: no second click comes, the
    -- window runs out, and the key button and the overrides end up exactly as
    -- they were before the click, in every state.
    single_right_click_changes_nothing_in_any_state = function(_, assert_eq)
        for _, case in ipairs(CLICK_STATES) do
            local world, _, db = newWorld()
            case.setup(world, db)
            Keys.Evaluate()

            local action = Keys.GetView().action
            local logBefore = #world.log
            local keyButtonBefore = world.keyButton
            local lureButtonBefore = world.lureButton
            local interactBefore = world.interact
            local castBefore = world.cast

            Keys.OnRightClickUp(false)
            world.release()
            world.runTimers()

            -- The fake client ran everything the window owed; the override set
            -- is back to what Evaluate had left behind.
            assert_eq(world.keyButton, keyButtonBefore, case.name .. ": key button unchanged")
            assert_eq(world.lureButton, lureButtonBefore, case.name .. ": lure button unchanged")
            assert_eq(world.interact, interactBefore, case.name .. ": interact override unchanged")
            assert_eq(world.cast, castBefore, case.name .. ": cast override unchanged")

            -- The log entries from the click and the expired window only
            -- contain calls the arm-and-disarm cycle legitimately makes. A
            -- "cast" entry is allowed only when the state's published action
            -- was "cast"; the re-evaluation after the window may re-apply the
            -- fish key's interact override, so "interact" is allowed. Any
            -- cvar-related entries ("setCVar") are also allowed since the
            -- re-evaluation syncs CVars, and the re-evaluation writes the
            -- equip button too, so "equip" is allowed.
            for index = logBefore + 1, #world.log do
                local entry = world.log[index]
                local ok = entry == "clear" or entry == "key" or entry == "lure"
                    or entry == "equip" or entry == "interact" or entry == "setCVar"
                    or (entry == "cast" and action == "cast")
                if not ok then
                    error(case.name .. ": unexpected log entry " .. tostring(entry))
                end
            end
        end
    end,

    -- The arm waits for the release: nothing is overridden inside the click
    -- event itself, only once the right button is actually up.
    double_right_click_waits_for_the_release = function(_, assert_eq)
        local world, _, _ = newWorld()
        world.equipped = 6256
        Keys.Evaluate()

        Keys.OnRightClickUp(false)
        -- Before the button comes up there is no override and no arm.
        assert_eq(world.cast, nil)
        assert_eq(Keys.armed, false)

        world.release()
        assert_eq(world.cast, "BUTTON2")
        assert_eq(Keys.armed, true)
    end,

    -- The mouseover guard is re-checked after the release, not at the click:
    -- the pointer may have moved onto a unit or object while waiting, and then
    -- the next right-click belongs to the game. With the pointer clear again a
    -- second round arms as usual.
    arm_rechecks_the_mouseover_after_the_release = function(_, assert_eq)
        local world, _, _ = newWorld()
        world.equipped = 6256
        Keys.Evaluate()

        Keys.OnRightClickUp(false)
        -- The pointer slid onto something during the wait for the release.
        world.mouseoverNow = true
        world.release()
        -- No BUTTON2 override was recorded and nothing armed.
        assert_eq(world.cast, nil)
        assert_eq(Keys.armed ~= true, true)

        -- Positive control: with the pointer clear the same round arms.
        world.mouseoverNow = false
        Keys.OnRightClickUp(false)
        world.release()
        assert_eq(world.cast, "BUTTON2")
        assert_eq(Keys.armed, true)
    end,

    -- With the right button physically down at arm time the cast override is
    -- refused: setting it now would aim the upcoming release at this cast and
    -- strand the player in mouselook.
    no_button2_override_is_set_while_the_right_button_is_down = function(_, assert_eq)
        local world, _, _ = newWorld()
        world.equipped = 6256
        Keys.Evaluate()

        world.rightDown = true
        Keys.OnRightClickUp(false)
        -- The fake runs the callback even though the button is still down.
        world.release()

        assert_eq(world.castWhileDown, true)
        assert_eq(Keys.armed, false)
        assert_eq(world.cast, nil)
    end,

    -- An Evaluate between the click and the release cancels the pending arm:
    -- the loot state means the second click must not take anything over.
    an_evaluate_between_click_and_release_cancels_the_arm = function(_, assert_eq)
        local world, _, _ = newWorld()
        world.equipped = 6256
        Keys.Evaluate()

        Keys.OnRightClickUp(false)
        -- Channeling with the bobber targeted now: the action is loot.
        world.channeling = true
        world.soft = "Fishing Bobber"
        Keys.Evaluate()
        world.release()

        assert_eq(world.cast, nil)
        assert_eq(Keys.armed, false)
    end,

    -- 23. The Cvars module on its own: saves before it changes, restores what
    -- is no longer wanted, and never errors on a missing database.
    cvars_sync_unit = function(_, assert_eq)
        -- A tiny fake env over a real store, so the writes actually land.
        local store = { A = "1" }
        local fakeEnv = {
            getCVar = function(name)
                return store[name]
            end,
            setCVar = function(name, value)
                store[name] = value
            end,
        }

        local db = {}
        Cvars.Sync(db, fakeEnv, { A = "2" })
        assert_eq(store.A, "2")
        assert_eq(db.restore.A, "1")
        assert_eq(Cvars.Changed(db), true)

        Cvars.Sync(db, fakeEnv, {})
        assert_eq(store.A, "1")
        assert_eq(db.restore, nil)
        assert_eq(Cvars.Changed(db), false)

        -- A missing database is a no-op, not an error.
        local ok = pcall(Cvars.Sync, nil, fakeEnv, { A = "2" })
        assert_eq(ok, true)
        assert_eq(store.A, "1")
    end,

    -- No pick made yet, so the Apply button falls to the strongest lure:
    -- 6533 (bonus 100) before 6532 (bonus 75) because Data.LURES is the
    -- preference order.
    pick_defaults_to_the_strongest_lure = function(_, assert_eq)
        local world, _, _ = newWorld()
        world.equipped = 6256
        world.bags = { [6533] = 3, [6532] = 4 }
        world.names = {
            [6533] = "Aquadynamic Fish Attractor",
            [6532] = "Bright Baubles",
        }
        Keys.Evaluate()
        assert_eq(world.lureButton, "/use [nocombat] item:6533\n/use [nocombat] 16")
        assert_eq(Keys.GetView().picked.id, 6533)
        assert_eq(#Keys.GetView().carried, 2)
    end,

    -- An explicit pick replaces the strongest lure on the Apply button, and
    -- the new pick goes straight through Evaluate so the window sees it.
    set_pick_changes_the_apply_macro = function(_, assert_eq)
        local world, _, _ = newWorld()
        world.equipped = 6256
        world.bags = { [6533] = 3, [6532] = 4 }
        world.names = {
            [6533] = "Aquadynamic Fish Attractor",
            [6532] = "Bright Baubles",
        }
        Keys.Evaluate()
        assert_eq(Keys.SetPick(6532), true)
        assert_eq(world.lureButton, "/use [nocombat] item:6532\n/use [nocombat] 16")
        assert_eq(Keys.GetView().picked.id, 6532)
    end,

    -- A pick made inside combat is refused: a secure button's macro cannot
    -- change in combat, so the lure button stays exactly as the last
    -- evaluation left it.
    set_pick_in_combat_is_ignored = function(_, assert_eq)
        local world, _, _ = newWorld()
        world.equipped = 6256
        world.bags = { [6533] = 3, [6532] = 4 }
        world.names = {
            [6533] = "Aquadynamic Fish Attractor",
            [6532] = "Bright Baubles",
        }
        Keys.Evaluate()
        local lureButtonBefore = world.lureButton
        world.combat = true
        assert_eq(Keys.SetPick(6532), false)
        assert_eq(world.lureButton, lureButtonBefore)
    end,

    -- 30. When the picked stack runs out the pick is dropped, and the button
    -- falls to the strongest lure left. With both stacks back the stale pick
    -- stays dropped, so the strongest is the default again.
    a_used_up_stack_moves_the_pick_on = function(_, assert_eq)
        local world, _, _ = newWorld()
        world.equipped = 6256
        world.bags = { [6533] = 3, [6532] = 4 }
        world.names = {
            [6533] = "Aquadynamic Fish Attractor",
            [6532] = "Bright Baubles",
        }
        Keys.Evaluate()
        assert_eq(Keys.SetPick(6532), true)
        assert_eq(world.lureButton, "/use [nocombat] item:6532\n/use [nocombat] 16")

        -- The Bright Baubles stack is used up: the gone lure leaves the list,
        -- Choose falls to the strongest left, and the button follows.
        world.bags = { [6533] = 3 }
        Keys.Evaluate()
        assert_eq(world.lureButton, "/use [nocombat] item:6533\n/use [nocombat] 16")

        -- Both stacks are back. The stale pick was dropped, so the strongest
        -- is the default again.
        world.bags = { [6533] = 3, [6532] = 4 }
        Keys.Evaluate()
        assert_eq(world.lureButton, "/use [nocombat] item:6533\n/use [nocombat] 16")
    end,

    -- 31. The Equip button appears while a pole sits in the bags and none is
    -- worn, and disappears once the pole is worn or the player is dead.
    equip_button_macro_follows_the_pole = function(_, assert_eq)
        local world, _, _ = newWorld()
        world.equipped = nil
        world.bags = { [6256] = 1 }
        Keys.Evaluate()
        assert_eq(world.equipButton, "/equip [nocombat] item:6256")

        -- Pole worn: there is nothing left to equip.
        world.equipped = 6256
        Keys.Evaluate()
        assert_eq(world.equipButton, nil)

        -- Dead with the pole back in the bags: no equipping while dead.
        world.equipped = nil
        world.dead = true
        Keys.Evaluate()
        assert_eq(world.equipButton, nil)
    end,

    -- 32. A lure already on the pole clears the lure button, yet the carried
    -- pick stays the pick: the enchant is what blocks the button, not the
    -- choice.
    a_lure_on_the_pole_keeps_the_pick_but_clears_the_macro = function(_, assert_eq)
        local world, _, _ = newWorld()
        world.equipped = 6256
        world.bags = { [6533] = 3, [6532] = 4 }
        world.names = {
            [6533] = "Aquadynamic Fish Attractor",
            [6532] = "Bright Baubles",
        }
        Keys.Evaluate()
        Keys.SetPick(6532)
        world.enchanted = true
        Keys.Evaluate()
        assert_eq(world.lureButton, nil)
        assert_eq(Keys.GetView().picked.id, 6532)
    end,
}