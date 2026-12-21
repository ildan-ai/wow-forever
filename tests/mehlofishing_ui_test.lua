-- UI.lua and Settings.lua against fresh namespaces with recording stubs, so
-- every expectation below checks one behavior in isolation.
local function newUI()
    local ns = {}
    local state = { log = {}, ns = ns, shown = false, view = nil, listener = nil, args = {} }
    -- Every stub call pushes its name; IsShown reads the mutable "shown".
    local function record(name)
        return function(...)
            state.log[#state.log + 1] = name
            if not state.args[name] then state.args[name] = {} end
            local args = state.args[name]
            args[#args + 1] = { ... }
        end
    end
    ns.Bar = {
        Show = function(...)
            -- A real window is shown by Show, unless a test refuses the build
            -- with state.refuseShow; that models a Show that never took.
            record("Show")(...)
            if not state.refuseShow then
                state.shown = true
            end
        end,
        Hide = record("Hide"),
        Refresh = record("Refresh"), Toggle = record("Toggle"),
        IsShown = function() return state.shown end,
    }
    ns.Tabs = { selected = "This session" }
    ns.Settings = { Open = function() state.log[#state.log + 1] = "open" end }
    ns.Keys = { GetView = function() return state.view end, OnChange = function(fn) state.listener = fn end }
    ns.db = { settings = { showBar = true } }
    assert(loadfile("MehloFishing/UI.lua"))("MehloFishing", ns)
    return ns.UI, state
end

return {
    -- The pole going on opens the bar once; later refreshes only repaint it.
    onview_shows_the_bar_once_when_the_pole_goes_on = function(_, assert_eq)
        local UI, s = newUI()
        UI.OnView({ poleWorn = true })
        assert_eq(s.log[1], "Show")
        UI.OnView({ poleWorn = true })
        assert_eq(s.log[2], "Refresh")
        assert_eq(s.log[3], "Refresh")
        assert_eq(#s.log, 3) -- no second Show while the state is unchanged
    end,

    -- A hidden bar stays hidden while showBar is off, transitions aside.
    onview_respects_the_show_bar_setting = function(_, assert_eq)
        local UI, s = newUI()
        s.ns.db.settings.showBar = false
        UI.OnView({ poleWorn = true })
        for _, e in ipairs(s.log) do
            assert_eq(e ~= "Show", true)
        end
        assert_eq(s.log[1], "Refresh")
    end,

    -- A Show that did not take (the build was refused) is retried on the next
    -- pass; a Show that took is never repeated. Count Show entries rather than
    -- fixed indexes because each OnView pass ends with a Refresh, so the second
    -- Show lands at log[3], not log[2].
    onview_retries_a_show_that_did_not_take = function(_, assert_eq)
        local UI, s = newUI()
        local function countShows()
            local n = 0
            for _, e in ipairs(s.log) do
                if e == "Show" then n = n + 1 end
            end
            return n
        end
        s.refuseShow = true
        UI.OnView({ poleWorn = true })
        assert_eq(countShows(), 1) -- first pass calls Show once
        s.refuseShow = false
        UI.OnView({ poleWorn = true })
        assert_eq(countShows(), 2) -- the refused Show is retried
        UI.OnView({ poleWorn = true })
        assert_eq(countShows(), 2) -- a Show that took is never repeated
    end,

    -- A window the player closes by hand stays closed.
    onview_does_not_reopen_a_window_closed_by_hand = function(_, assert_eq)
        local UI, s = newUI()
        UI.OnView({ poleWorn = true }) -- Show runs and takes
        s.shown = false -- the player closed it by hand
        UI.OnView({ poleWorn = true })
        local shows = 0
        for _, e in ipairs(s.log) do
            if e == "Show" then shows = shows + 1 end
        end
        assert_eq(shows, 1) -- no second Show for a hand-closed window
    end,

    -- The pole coming off hides only a bar that is actually open. Count Hide
    -- entries rather than using fixed indexes because each OnView pass ends
    -- with a Refresh, so an index-based check could match the wrong entry.
    onview_hides_only_an_open_bar_when_the_pole_comes_off = function(_, assert_eq)
        local UI, s = newUI()
        local function countHides()
            local n = 0
            for _, e in ipairs(s.log) do
                if e == "Hide" then n = n + 1 end
            end
            return n
        end
        -- The pole comes off while the bar is open, so the bar closes once.
        UI.OnView({ poleWorn = true }) -- the stub Show sets state.shown
        UI.OnView({ poleWorn = false })
        assert_eq(countHides(), 1) -- an open bar closes
        -- A closed bar gets no extra Hide.
        UI.OnView({ poleWorn = true })
        s.shown = false
        UI.OnView({ poleWorn = false })
        assert_eq(countHides(), 1) -- a closed bar stays closed
    end,

    -- Anything not a table (nil here) never reaches the bar.
    onview_ignores_a_non_table = function(_, assert_eq)
        local UI, s = newUI()
        UI.OnView(nil)
        assert_eq(#s.log, 0)
    end,

    -- One slash word picks the action; unknown words get the help line.
    slash_routes_words = function(_, assert_eq)
        local UI, s = newUI()
        local savedCmds, savedPrint = _G.SlashCmdList, _G.print
        local lines = {}
        _G.SlashCmdList = {}
        _G.print = function(text) lines[#lines + 1] = text end
        UI.Slash("")
        assert_eq(s.log[1], "Toggle")
        UI.Slash("catches")
        assert_eq(s.log[2], "Show")
        UI.Slash("Settings")
        assert_eq(s.log[3], "open")
        UI.Slash("options")
        assert_eq(s.log[4], "open")
        UI.Slash("bogus")
        assert_eq(#lines, 1)
        assert_eq(lines[1]:find("/mehlofishing catches", 1, true) ~= nil, true)
        _G.SlashCmdList, _G.print = savedCmds, savedPrint
    end,

    -- ToggleCatches opens the bar on the Lifetime tab when it is not shown.
    toggle_catches_opens_on_lifetime = function(_, assert_eq)
        local UI, s = newUI()
        UI.ToggleCatches()
        assert_eq(s.log[#s.log], "Show")
        local showArgs = s.args["Show"]
        assert_eq(showArgs[#showArgs][1], "Lifetime")
    end,

    -- ToggleCatches hides the bar when it is already shown on Lifetime.
    toggle_catches_closes_when_already_on_lifetime = function(_, assert_eq)
        local UI, s = newUI()
        s.shown = true
        s.ns.Tabs.selected = "Lifetime"
        UI.ToggleCatches()
        assert_eq(s.log[#s.log], "Hide")
    end,

    -- Init registers the slash command and listener once, at both ends.
    init_registers_slash_and_listener_once = function(_, assert_eq)
        local UI, s = newUI()
        local savedCmds, savedSlash = _G.SlashCmdList, _G.SLASH_MEHLOFISHING1
        _G.SlashCmdList = {}
        s.view = { poleWorn = false }
        UI.Init()
        UI.Init() -- the guard must keep the second pass from re-registering
        assert_eq(_G.SlashCmdList.MEHLOFISHING == UI.Slash, true)
        assert_eq(_G.SLASH_MEHLOFISHING1, "/mehlofishing")
        assert_eq(s.listener == UI.OnView, true)
        assert_eq(#s.log, 1) -- one OnView pass inside Init only
        _G.SlashCmdList, _G.SLASH_MEHLOFISHING1 = savedCmds, savedSlash
    end,

    -- With the client API absent the registration simply does nothing.
    register_without_the_settings_api_is_a_no_op = function(_, assert_eq)
        local sn = { db = { settings = {} }, Keys = { Evaluate = function() end } }
        assert(loadfile("MehloFishing/Settings.lua"))("MehloFishing", sn)
        local saved = _G.Settings
        _G.Settings = nil
        assert_eq(pcall(sn.Settings.Register), true)
        _G.Settings = saved
    end,

    -- Exactly four variables, exact labels, and the recast disclaimer in the
    -- double-click tooltip are what players see in the options window.
    register_uses_the_exact_labels = function(_, assert_eq)
        local sn = { db = { settings = {} }, Keys = { Evaluate = function() end } }
        assert(loadfile("MehloFishing/Settings.lua"))("MehloFishing", sn)
        local saved = _G.Settings
        local vars, tips = {}, {}
        local cat = {}
        _G.Settings = {
            RegisterVerticalLayoutCategory = function() return cat end,
            RegisterAddOnSetting = function(category, variable, key, tbl, kind, label, def)
                vars[#vars + 1] = { variable, label }
                return { SetValueChangedCallback = function() end }
            end,
            CreateCheckbox = function(category, setting, tooltip) tips[#tips + 1] = tooltip end,
            RegisterAddOnCategory = function() end,
        }
        sn.Settings.Register()
        assert_eq(#vars, 4)
        for _, v in ipairs(vars) do
            if v[1] == "MEHLOFISHING_DOUBLE_CLICK" then
                assert_eq(v[2], "Double right-click casts Fishing (pole on only)")
            end
        end
        local found = false
        for _, t in ipairs(tips) do
            if string.find(string.lower(t), "no automatic recast", 1, true) then found = true end
        end
        assert_eq(found, true)
        _G.Settings = saved
    end,
}