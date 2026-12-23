local _, ns = ...

local Data = ns.Data
local Pick = ns.Pick
local Cvars = ns.Cvars
local Keys = {}

-- The state machine that decides what the one fish key does. It reads the
-- world only through env, a table the caller supplies, so the same rules run
-- against a fake in tests and against the real client in play; no client
-- global is touched here. Two hard rules shape every step below: nothing is
-- cast, equipped or looted while in combat, and a key binding change that
-- falls inside combat is remembered in Keys.pending and done at the end of
-- combat instead. Only override bindings on the addon's own frame are ever
-- written, through the functions env provides, so a binding the player made
-- themselves stays untouched.

-- Store the pieces every later call needs: the env table the caller built,
-- the saved database from Data.EnsureDB, and the state this machine carries
-- between evaluations. Every counter starts fresh, so a login begins with no
-- memory of the last session's clicks.
function Keys.Init(env, db)
    Keys.env = env
    Keys.db = db
    Keys.view = {}
    Keys.pending = false
    Keys.armed = false
    Keys.armToken = 0
    Keys.trip = 0
    Keys.wasWorn = nil
    Keys.pickedLure = nil
    Keys.loggedOut = false
    Keys.listeners = {}
end

-- Register one callback for view changes. Listeners get the finished view as
-- their only argument. A listener is free to throw; each call runs inside a
-- pcall, so one bad listener cannot stop the others from being told.
function Keys.OnChange(fn)
    Keys.listeners[#Keys.listeners + 1] = fn
end

-- Hand out the last view. It is the same table Evaluate builds, so reading it
-- costs nothing and callers see the newest answer once Evaluate has run.
function Keys.GetView()
    return Keys.view
end

-- Notify every registered listener about a new view. Each one is called inside
-- its own pcall so a broken listener neither stops the loop nor leaks an error
-- into whatever drove this refresh.
local function notifyListeners(view)
    for index = 1, #Keys.listeners do
        local fn = Keys.listeners[index]
        if type(fn) == "function" then
            pcall(fn, view)
        end
    end
end

-- Apply one action to a key override. The fish key's loot press and the double
-- right-click share this one function so the two cannot diverge on what an
-- action means: "loot" overrides the fish key buttons with Interact With
-- Target and reports true, "cast" overrides the given button to cast Fishing
-- and reports true, any other action ("equip", "wait", "none") returns false
-- and changes nothing.
local function overrideForAction(env, action, keys)
    if action == "loot" then
        env.overrideInteract(keys)
        return true
    end
    if action == "cast" then
        env.overrideCast(keys[1])
        return true
    end
    return false
end

-- One pass over the whole fishing state. This is the single place the one key
-- is allowed to change anything: it reads counts, gear and channeling, asks
-- Data.NextAction for the decision, writes the key button and the lure button,
-- syncs the CVars, publishes a view and tells the listeners. It never errors
-- out in combat: a combat pass only remembers that a refresh is owed.
function Keys.Evaluate()
    -- Nothing can be judged without a save and a world to read.
    if Keys.db == nil or Keys.env == nil then
        return
    end

    -- After logout nothing may raise a setting again.
    if Keys.loggedOut then
        return
    end

    -- In combat nothing changes: not the buttons, not the CVars. The pass is
    -- marked owed so the end of combat knows to run a real evaluation.
    if Keys.env.inCombat() == true then
        Keys.pending = true
        return
    end

    -- Out of combat the owed refresh is spent and any half-finished double
    -- click is abandoned, so a stale armed flag can never linger.
    Keys.pending = false
    Keys.armed = false

    local env = Keys.env

    -- Counts default to an empty table so FindPole and FindLure always get a
    -- table they can walk.
    local counts = env.bagCounts() or {}
    local equipped = env.equippedID()
    -- A dead player or a ghost is not fishing: nothing may stay changed or
    -- armed while the player is dead, so the pole counts as not worn. The read
    -- goes through env.isDead when it is there; a missing reader never reads
    -- as dead.
    local dead = type(env.isDead) == "function" and env.isDead() == true
    -- Wearing a pole means the item in the main hand is one of the known
    -- poles, decided by the set in one lookup.
    local poleWorn = (not dead) and (equipped ~= nil and Data.POLES[equipped] == true)
    local bagPoleID = Data.FindPole(counts)
    -- A bobber can only be out while a pole is worn, so a channel with no
    -- pole worn does not count as fishing.
    local channeling = poleWorn and env.channeling() == true

    -- Whether the soft interact target is the bobber. While not channeling the
    -- question is not asked, so the answer stays nil. When the client can say
    -- there is a target, the name must match the bobber exactly; when it says
    -- there is none, the answer is false.
    local bobberTargeted = nil
    if channeling and env.softTargetName() ~= nil then
        local name = env.softTargetName()
        bobberTargeted = (name == Data.BOBBER_NAME)
    end

    -- Count how often the pole goes back on. The reset fires on the change to
    -- worn, so the count never carries over from an earlier wearing of a pole.
    if poleWorn and Keys.wasWorn ~= true then
        Keys.trip = 0
    end
    Keys.wasWorn = poleWorn

    -- The decision itself lives in Data so the rule order is written once.
    -- Combat is already cleared above, so this pass reports inCombat false.
    local action = Data.NextAction({
        settingOn = Keys.db.settings.oneKey ~= false,
        inCombat = false,
        poleWorn = poleWorn,
        poleInBags = bagPoleID,
        channeling = channeling,
        bobberTargeted = bobberTargeted,
    })
    -- A dead player is never equipping or fishing, even when a spare pole sits in
    -- the bags: NextAction would say "equip", so force "none" while dead.
    if dead then action = "none" end

    -- Every override the addon may have set is removed first, so a decision
    -- never leaves an old binding behind. The player's own bindings are never
    -- touched: env only exposes overrides on the addon's own frame.
    env.clearOverrides()
    if action == "equip" then
        env.setKeyButton("/equip [nocombat] item:" .. bagPoleID)
    elseif action == "cast" then
        env.setKeyButton("/cast [nocombat] Fishing")
    elseif action == "loot" then
        -- The catch is opened by interacting with the bobber: the one key is
        -- cleared and the fish keys become Interact With Target until the
        -- next evaluation puts them back. Routed through overrideForAction so
        -- the loot press of the fish key and the double right-click mean the
        -- same thing.
        env.setKeyButton(nil)
        overrideForAction(env, "loot", env.fishKeys())
    else
        -- "wait" and "none" both leave the key doing nothing of its own.
        env.setKeyButton(nil)
    end

    -- Splash volumes while the pole is worn, soft interact only while a bobber
    -- is out, originals back otherwise.
    Cvars.Sync(Keys.db, env, Data.DesiredCVars(Keys.db.settings, poleWorn, channeling))

    -- Which lure the Apply button uses: every lure carried, strongest first,
    -- with the player's explicit pick on top of it. The explicit choice is
    -- kept only while it is still carried: once the last of a stack is used
    -- up the lure leaves the list, Choose falls to the strongest left, and
    -- dropping the stale pick here is how a used-up stack moves the pick on.
    local carried = Pick.Carried(counts, env.itemName, env.itemIcon)
    local picked = Pick.Choose(carried, Keys.pickedLure)
    if Keys.pickedLure ~= nil and (picked == nil or picked.id ~= Keys.pickedLure) then
        Keys.pickedLure = nil
    end

    -- The lure is only worth a button when a pole is worn, a lure is picked
    -- and no enchant sits on the pole yet. Its macro uses the picked lure
    -- item first, which puts the temporary enchant on the main hand, then
    -- casts Fishing: the two lines are one press that both applies the bonus
    -- and starts the channel.
    local lureOn = env.mainHandEnchanted() == true
    if poleWorn and picked and not lureOn then
        env.setLureButton("/use [nocombat] item:" .. picked.id .. "\n/use [nocombat] 16")
    else
        env.setLureButton(nil)
    end

    -- The Equip button of the window: one secure press that wears the pole,
    -- for the state where a pole sits in the bags and none is worn. It is
    -- only written here, outside combat: the combat pass above returns before
    -- this line, and a secure button's macro cannot change in combat anyway.
    if not poleWorn and bagPoleID ~= nil and not dead then
        env.setEquipButton("/equip [nocombat] item:" .. bagPoleID)
    else
        env.setEquipButton(nil)
    end

    -- Publish what was seen and decided. hasKey answers whether any key is
    -- bound to the fish key action at all. The poleID names the pole that is
    -- actually being worn, which is what labels the bar; without a worn pole it
    -- falls back to the best pole carried in the bags. The carried list and
    -- the picked entry feed the lure picker, and lureID, lureCount and
    -- lureName keep working for the window code that still reads them.
    Keys.view = {
        action = action,
        poleWorn = poleWorn,
        poleID = poleWorn and equipped or bagPoleID,
        channeling = channeling,
        carried = carried,
        picked = picked,
        lureID = picked and picked.id,
        lureCount = picked and picked.count,
        lureName = picked and picked.name,
        lureOn = lureOn,
        hasKey = (#env.fishKeys() > 0),
        trip = Keys.trip,
    }
    notifyListeners(Keys.view)
end

-- Set the lure the player picked for the Apply button. The picker only
-- changes which lure the button uses, so this is all the pick memory the
-- machine keeps, and the new pick goes straight through Evaluate for the
-- window to see. The call does nothing and answers false in combat or without
-- a machine: a secure button's macro cannot change in combat, so a pick made
-- there could never reach the button.
function Keys.SetPick(id)
    if Keys.db == nil or Keys.env == nil then
        return false
    end
    if Keys.env.inCombat() == true then
        return false
    end
    Keys.pickedLure = id
    Keys.Evaluate()
    return true
end

-- Add one more catch to the trip counter. Only a real amount adds: anything
-- below one or not a number is ignored, so a stray value cannot move the count.
-- The published view is kept in step and the listeners hear the change.
function Keys.AddTrip(n)
    if type(n) ~= "number" or n < 1 then
        return
    end
    Keys.trip = Keys.trip + n
    if type(Keys.view) == "table" then
        Keys.view.trip = Keys.trip
    end
    notifyListeners(Keys.view)
end

-- Combat began. The overrides are dropped now, before lockdown: after this
-- event bindings can no longer be written, so this is the last safe moment.
-- This also notes that a refresh is owed and drops any half-finished double
-- click, because a click released inside combat must never lead a cast.
function Keys.OnCombatStart()
    if Keys.env ~= nil and type(Keys.env.clearOverrides) == "function" then
        Keys.env.clearOverrides()
    end
    Keys.pending = true
    Keys.armed = false
end

-- Combat ended. The owed refresh runs now, which is also where a change that
-- fell inside combat would be applied.
function Keys.OnCombatEnd()
    Keys.Evaluate()
end

-- The client saves these settings itself, so they are put back before it does;
-- only the settings are touched (no bindings, buttons or redraw), in or out of
-- combat.
function Keys.OnLogout()
    Keys.loggedOut = true
    if Keys.db == nil or Keys.env == nil then
        return
    end
    Cvars.Sync(Keys.db, Keys.env, {})
end

-- The first release of a right-click pair. The arm happens only while no
-- bobber is out: with a bobber out BUTTON2 is never overridden, so the game's
-- own right-click keeps working on it. It is also never done inside the click
-- event itself: the arm steps are deferred until the right button is
-- physically up (env.afterRelease). Setting the binding while the press is
-- still held would send the release somewhere else and can leave the game
-- stuck in mouselook. Guards: the double click setting is on, the pole is
-- worn, the player is out of combat, nothing is under the mouse, a click is
-- not already waiting, and no bobber is out. A token marks this arm so a
-- later click cannot clear the wrong one, and the timer re-evaluates once the
-- window passes, which is what takes the override back off.
function Keys.OnRightClickUp(mouseoverExists)
    if Keys.db == nil or Keys.env == nil then
        return
    end
    if Keys.db.settings.doubleClick == false then
        return
    end
    if Keys.view.poleWorn ~= true then
        return
    end
    if Keys.env.inCombat() == true then
        return
    end
    if mouseoverExists == true then
        return
    end
    if Keys.armed == true then
        return
    end
    -- While a bobber is out BUTTON2 must stay free: with "One key" off the
    -- action is "none" although double right-click is its own setting, so the
    -- action value cannot be the gate here.
    if Keys.view.channeling == true then
        return
    end

    local env = Keys.env

    -- The arm steps, run once the right button is actually up. Every guard is
    -- re-checked here because the world may have changed between the click and
    -- the release.
    local function arm()
        if Keys.db == nil or Keys.env == nil then
            return
        end
        if Keys.db.settings.doubleClick == false then
            return
        end
        if Keys.view.poleWorn ~= true then
            return
        end
        if Keys.env.inCombat() == true then
            return
        end
        if Keys.armed == true then
            return
        end
        -- While a bobber is out the game's own right-click on it must stay
        -- free, so the override is never set then.
        if Keys.view.channeling == true then
            return
        end
        -- The pointer may have moved onto a unit or object while waiting for the
        -- release; then the next right-click is the game's own.
        if type(env.mouseOver) == "function" and env.mouseOver() == true then
            return
        end
        if env.overrideCast("BUTTON2") == false then
            return
        end
        Keys.armed = true
        Keys.armToken = Keys.armToken + 1
        local token = Keys.armToken
        env.after(Data.DOUBLE_CLICK_WINDOW, function()
            -- Still this same arm? Then the window ran out with no second
            -- click, so disarm and let Evaluate drop the override.
            if Keys.armToken == token and Keys.armed then
                Keys.armed = false
                Keys.Evaluate()
            end
        end)
    end

    if type(env.afterRelease) == "function" then
        env.afterRelease(arm)
    else
        arm()
    end
end

ns.Keys = Keys
