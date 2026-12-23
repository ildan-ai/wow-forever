local _, ns = ...

local UI = {}

-- Called once at PLAYER_LOGIN, after Core has built the database. Registers
-- the view listener and the slash command, then runs one OnView pass so a pole
-- already worn at login still opens the bar.
function UI.Init()
    if UI.inited then
        return
    end
    UI.inited = true

    if type(ns.Keys) == "table" and type(ns.Keys.OnChange) == "function" then
        ns.Keys.OnChange(UI.OnView)
    end

    if type(_G.SlashCmdList) == "table" then
        _G.SLASH_MEHLOFISHING1 = "/mehlofishing"
        _G.SlashCmdList["MEHLOFISHING"] = UI.Slash
    end

    UI.OnView(ns.Keys.GetView())
end

-- Show or hide the bar on the transitions only: a bar the player opened with
-- the slash command must not be closed or reopened by every refresh, so the
-- Show/Hide runs only when the worn state actually changes. Remembering
-- wasWorn here is what tells the two states apart. A transition inside combat
-- is fine: the window can be built and shown in a fight, and a Show that does
-- not take is retried, so
-- openPending stays true until IsShown confirms the window; a window the
-- player closes by hand does not reopen, because that Show took and cleared
-- the pending flag.
function UI.OnView(view)
    if view == nil or type(view) ~= "table" then
        return
    end
    local poleWorn = (view.poleWorn == true)
    if poleWorn then
        -- A pole already worn opens the bar on the first pass too, so a Show
        -- refused by a refused build is retried while openPending stays true.
        if UI.wasWorn ~= true or UI.openPending then
            -- Show only while the setting is on.
            if type(ns.db) == "table" and type(ns.db.settings) == "table" and ns.db.settings.showBar ~= false then
                ns.Bar.Show()
                UI.openPending = (ns.Bar.IsShown() ~= true)
            end
        end
        -- A session opens with the pole going on, whether or not the bar shows.
        -- Only this transition counts: wasWorn nil is the first pass after login
        -- or reload, where a pole already worn never opened a session.
        if UI.wasWorn == false
            and ns.Session ~= nil
            and ns.Core ~= nil
            and type(_G.time) == "function" then
            local zone = ns.Core.CurrentZone()
            if zone ~= nil then
                ns.Session.PoleOn(zone, _G.time())
            end
        end
    elseif (not poleWorn) and UI.wasWorn == true then
        -- The pole just came off: close the bar, but only if it is actually open.
        if ns.Bar.IsShown() then
            ns.Bar.Hide()
        end
    end
    if not poleWorn then
        UI.openPending = false
    end
    UI.wasWorn = poleWorn
    ns.Bar.Refresh()
end

-- The "show the bar" setting changed: the bar follows the setting right away,
-- not the next pole change, so the checkbox feels immediate.
function UI.RefreshBar()
    local view = ns.Keys.GetView()
    local poleWorn = (type(view) == "table" and view.poleWorn == true)
    local showBar = (type(ns.db) == "table" and type(ns.db.settings) == "table" and ns.db.settings.showBar ~= false)
    if (not showBar) and poleWorn then
        ns.Bar.Hide()
    elseif showBar and poleWorn then
        ns.Bar.Show()
    end
    ns.Bar.Refresh()
end

-- A new catch landed: the one window repaints its body from the same data.
function UI.RefreshCatches()
    ns.Bar.Refresh()
end

-- Compartment click and slash "catches": open the one window on the Lifetime
-- tab, or close it when it already shows that tab.
function UI.ToggleCatches()
    if ns.Bar.IsShown() and ns.Tabs ~= nil and ns.Tabs.selected == "Lifetime" then
        ns.Bar.Hide()
    else
        ns.Bar.Show("Lifetime")
    end
end

-- The slash command. One word selects the action: "catches" for the log,
-- "settings" or "options" for the options page, empty toggles the bar, and
-- anything else prints the one help line that names all three.
function UI.Slash(msg)
    local word = string.lower(string.match(msg or "", "^%s*(%S*)"))
    if word == "catches" then
        UI.ToggleCatches()
    elseif word == "settings" or word == "options" then
        if ns.Settings ~= nil and type(ns.Settings.Open) == "function" then
            ns.Settings.Open()
        end
    elseif word == "" then
        ns.Bar.Toggle()
    else
        if type(_G.print) == "function" then
            _G.print("Mehlo Fishing: /mehlofishing opens the bar, /mehlofishing catches opens the catch log, /mehlofishing settings opens the options.")
        end
    end
end

-- The bar remembers why it hid, so the reopen after loading only fires when
-- the player did not close it.

-- The world is loading again, so any hide that follows is the game's own
-- close, not the player's choice.
function UI.LeavingWorld()
    ns.Bar.loading = true
end

-- Reopen the bar one frame after entering the world. The wait is needed
-- because the game's own PLAYER_ENTERING_WORLD handler runs CloseSpecialWins
-- and may run after ours, closing every window in UISpecialFrames, so an
-- immediate reopen would be hidden again.
function UI.EnteredWorld()
    local function fn()
        ns.Bar.loading = false
        local view = ns.Keys.GetView()
        local poleWorn = (type(view) == "table" and view.poleWorn == true)
        local showBar = (type(ns.db) == "table" and type(ns.db.settings) == "table" and ns.db.settings.showBar ~= false)
        if poleWorn and showBar and ns.Bar.closedByPlayer ~= true and ns.Bar.IsShown() ~= true then
            ns.Bar.Show()
            UI.openPending = (ns.Bar.IsShown() ~= true)
        end
    end
    if type(_G.C_Timer) == "table" and type(_G.C_Timer.After) == "function" then
        _G.C_Timer.After(0, fn)
    else
        fn()
    end
end

ns.UI = UI