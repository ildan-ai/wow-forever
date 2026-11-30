-- Tests for MehloBags/Interact.lua. Plan() is pure, so it runs against
-- plain tables; the event wiring is exercised with a fresh ns per test,
-- because the runner shares one ns across all files and the wiring hangs
-- a frame build on CreateFrame at load time.
local ns = ...
local tests = {}

-- Settable combat flag: the stub _G.InCombatLockdown reads this, and tests
-- flip it between calls.
local combatNow = false
local combatSaved
local combatWasNil

local function stubCombat(value)
    combatSaved = _G.InCombatLockdown
    combatWasNil = combatSaved == nil
    combatNow = value
    _G.InCombatLockdown = function() return combatNow end
end

local function restoreCombat()
    if combatWasNil then
        _G.InCombatLockdown = nil
    else
        _G.InCombatLockdown = combatSaved
    end
end

-- Recording UI stub: IsShown and OpenedFor read settable fields, the
-- open/close calls append to a shared recording list.
local function makeUI(recording)
    local ui = {}
    ui.shown = false
    ui.openedFor = nil
    ui.IsShown = function() return ui.shown end
    ui.OpenedFor = function() return ui.openedFor end
    ui.OpenFor = function(_, reason, view)
        recording[#recording + 1] = { "OpenFor", reason, view }
    end
    ui.CloseFor = function(_, reason)
        recording[#recording + 1] = { "CloseFor", reason }
    end
    ui.CloseWhenOutOfCombat = function(_, reason)
        recording[#recording + 1] = { "CloseWhenOutOfCombat", reason }
    end
    return ui
end

-- Load Interact.lua into a fresh table. Saves and restores _G.CreateFrame
-- around the chunk, records the registered events and the OnEvent handler,
-- and returns the fresh ns, the events, the handler and the recording list.
local function load(withUI)
    local savedCreate = _G.CreateFrame
    local events = {}
    local handlers = {}
    _G.CreateFrame = function()
        return {
            RegisterEvent = function(_, event)
                events[#events + 1] = event
            end,
            SetScript = function(_, script, fn)
                handlers[script] = fn
            end,
        }
    end
    local recording = {}
    local mine = {
        db = { settings = { replaceBags = true } },
        Secure = { Available = function() return true end },
        UI = withUI and makeUI(recording) or nil,
    }
    local chunk = loadfile("MehloBags/Interact.lua")
    assert(chunk, "cannot load MehloBags/Interact.lua")
    chunk("MehloBags", mine)
    _G.CreateFrame = savedCreate
    return mine, events, handlers.OnEvent, recording
end

-- Fire the wiring's OnEvent handler the way WoW would.
local function fire(handler, event)
    handler(nil, event)
end

function tests.PlanOpensForTheThreeInteractions(ns, assert_eq)
    local mine = load(false)
    local ctx = { replace = true, available = true, inCombat = false, shown = false }
    local plan = mine.Interact.Plan("MAIL_SHOW", ctx)
    assert_eq(plan.action, "open", "mailbox action")
    assert_eq(plan.reason, "mail", "mailbox reason")
    assert_eq(plan.view, "Bags", "mailbox view")
    plan = mine.Interact.Plan("MERCHANT_SHOW", ctx)
    assert_eq(plan.action, "open", "vendor action")
    assert_eq(plan.reason, "merchant", "vendor reason")
    assert_eq(plan.view, "Bags", "vendor view")
    plan = mine.Interact.Plan("BANKFRAME_OPENED", ctx)
    assert_eq(plan.action, "open", "bank action")
    assert_eq(plan.reason, "bank", "bank reason")
    assert_eq(plan.view, "Bank", "bank view")
end

function tests.PlanNeedsTheSettingAndTheSecureLayer(ns, assert_eq)
    local mine = load(false)
    local base = { available = true, inCombat = false, shown = false }
    for _, replace in ipairs({ false, nil, "yes" }) do
        local ctx = { replace = replace, available = true }
        assert_eq(mine.Interact.Plan("MAIL_SHOW", ctx), nil,
            "replace " .. tostring(replace) .. " must not open")
    end
    local ctx = { replace = true, available = false }
    assert_eq(mine.Interact.Plan("MAIL_SHOW", ctx), nil,
        "secure layer unavailable must not open")
    assert_eq(mine.Interact.Plan("MAIL_SHOW", base), nil,
        "missing replace and available must not open")
end

function tests.PlanNeverOpensInCombatOrOverAnOpenWindow(ns, assert_eq)
    local mine = load(false)
    local ctx = { replace = true, available = true, inCombat = true, shown = false }
    assert_eq(mine.Interact.Plan("MERCHANT_SHOW", ctx), nil,
        "combat must not open")
    ctx = { replace = true, available = true, inCombat = false, shown = true }
    assert_eq(mine.Interact.Plan("BANKFRAME_OPENED", ctx), nil,
        "already shown must not open")
end

function tests.PlanClosesOnlyWhatItOpened(ns, assert_eq)
    local mine = load(false)
    local plan = mine.Interact.Plan("MAIL_CLOSED", { openedFor = "mail", inCombat = false })
    assert_eq(plan.action, "close", "matching open closes")
    assert_eq(plan.reason, "mail", "matching open reason")
    plan = mine.Interact.Plan("MERCHANT_CLOSED", { openedFor = "merchant", inCombat = false })
    assert_eq(plan.action, "close", "matching vendor open closes")
    assert_eq(plan.reason, "merchant", "matching vendor reason")
    plan = mine.Interact.Plan("BANKFRAME_CLOSED", { openedFor = "bank", inCombat = false })
    assert_eq(plan.action, "close", "matching bank open closes")
    assert_eq(plan.reason, "bank", "matching bank reason")
    assert_eq(mine.Interact.Plan("MAIL_CLOSED", { openedFor = nil, inCombat = false }),
        nil, "no tracked open must not close")
    assert_eq(mine.Interact.Plan("MAIL_CLOSED", { openedFor = "merchant", inCombat = false }),
        nil, "another reason must not close")
end

function tests.PlanDefersTheCloseInCombat(ns, assert_eq)
    local mine = load(false)
    local plan = mine.Interact.Plan("MAIL_CLOSED", { openedFor = "mail", inCombat = true })
    assert_eq(plan.action, "closeLater", "combat defers the close")
    assert_eq(plan.reason, "mail", "deferred close reason")
    plan = mine.Interact.Plan("BANKFRAME_CLOSED", { openedFor = "bank", inCombat = true })
    assert_eq(plan.action, "closeLater", "bank close defers too")
end

function tests.PlanIgnoresOtherEventsAndBadContext(ns, assert_eq)
    local mine = load(false)
    local ctx = { replace = true, available = true, inCombat = false, shown = false }
    assert_eq(mine.Interact.Plan("PLAYER_LOGIN", ctx), nil,
        "unrelated event must be nil")
    assert_eq(mine.Interact.Plan("BAG_UPDATE", ctx), nil,
        "bag event must be nil")
    assert_eq(mine.Interact.Plan("MAIL_SHOW", nil), nil,
        "nil ctx must be nil")
    assert_eq(mine.Interact.Plan("MAIL_SHOW", "open"), nil,
        "non-table ctx must be nil")
end

function tests.EventsListsSixEvents(ns, assert_eq)
    local mine = load(false)
    local events = mine.Interact.Events()
    assert_eq(#events, 6, "six events listed")
    local seen = {}
    for _, event in ipairs(events) do
        assert_eq(type(event), "string", "event name is a string")
        seen[event] = true
    end
    for _, event in ipairs({ "MAIL_SHOW", "MERCHANT_SHOW", "BANKFRAME_OPENED",
                             "MAIL_CLOSED", "MERCHANT_CLOSED", "BANKFRAME_CLOSED" }) do
        assert_eq(seen[event], true, event .. " listed")
    end
end

function tests.WiringRegistersEveryEvent(ns, assert_eq)
    local mine, events = load(true)
    assert_eq(type(mine.Interact), "table", "Interact hangs on the ns")
    local listed = mine.Interact.Events()
    assert_eq(#events, #listed, "one registration per listed event")
    local registered = {}
    for _, event in ipairs(events) do
        registered[event] = true
    end
    for _, event in ipairs(listed) do
        assert_eq(registered[event], true, event .. " registered")
    end
end

function tests.HandlerOpensTheWindowForAMailbox(ns, assert_eq)
    stubCombat(false)
    local mine, _, handler, recording = load(true)
    mine.UI.shown = false
    fire(handler, "MAIL_SHOW")
    restoreCombat()
    assert_eq(#recording, 1, "exactly one call recorded")
    assert_eq(recording[1][1], "OpenFor", "open call")
    assert_eq(recording[1][2], "mail", "mailbox reason")
    assert_eq(recording[1][3], "Bags", "bags view")
end

function tests.HandlerOpensTheBankView(ns, assert_eq)
    stubCombat(false)
    local mine, _, handler, recording = load(true)
    mine.UI.shown = false
    fire(handler, "BANKFRAME_OPENED")
    restoreCombat()
    assert_eq(#recording, 1, "exactly one call recorded")
    assert_eq(recording[1][1], "OpenFor", "open call")
    assert_eq(recording[1][2], "bank", "bank reason")
    assert_eq(recording[1][3], "Bank", "bank view")
end

function tests.HandlerDoesNothingWithTheSettingOff(ns, assert_eq)
    stubCombat(false)
    local mine, _, handler, recording = load(true)
    mine.db.settings.replaceBags = false
    fire(handler, "MAIL_SHOW")
    fire(handler, "BANKFRAME_OPENED")
    restoreCombat()
    assert_eq(#recording, 0, "setting off records nothing")
end

function tests.HandlerDoesNothingInCombat(ns, assert_eq)
    stubCombat(true)
    local mine, _, handler, recording = load(true)
    fire(handler, "MAIL_SHOW")
    fire(handler, "MERCHANT_SHOW")
    restoreCombat()
    assert_eq(#recording, 0, "combat records nothing")
end

function tests.HandlerDoesNothingWhenTheWindowIsAlreadyShown(ns, assert_eq)
    stubCombat(false)
    local mine, _, handler, recording = load(true)
    mine.UI.shown = true
    fire(handler, "MAIL_SHOW")
    restoreCombat()
    assert_eq(#recording, 0, "already shown records nothing")
end

function tests.HandlerClosesOnlyItsOwnOpen(ns, assert_eq)
    stubCombat(false)
    local mine, _, handler, recording = load(true)
    mine.UI.openedFor = "mail"
    fire(handler, "MAIL_CLOSED")
    assert_eq(#recording, 1, "own open is closed")
    assert_eq(recording[1][1], "CloseFor", "close call")
    assert_eq(recording[1][2], "mail", "close reason")
    fire(handler, "MERCHANT_CLOSED")
    assert_eq(#recording, 1, "another reason records nothing")
    mine.UI.openedFor = nil
    fire(handler, "MAIL_CLOSED")
    assert_eq(#recording, 1, "no tracked open records nothing")
    restoreCombat()
end

function tests.HandlerClosesLaterInCombat(ns, assert_eq)
    stubCombat(true)
    local mine, _, handler, recording = load(true)
    mine.UI.openedFor = "mail"
    fire(handler, "MAIL_CLOSED")
    restoreCombat()
    assert_eq(#recording, 1, "exactly one call recorded")
    assert_eq(recording[1][1], "CloseWhenOutOfCombat", "deferred close call")
    assert_eq(recording[1][2], "mail", "deferred close reason")
end

function tests.HandlerSurvivesMissingUI(ns, assert_eq)
    stubCombat(false)
    local mine, _, handler = load(false)
    mine.UI = nil
    local ok, err = pcall(fire, handler, "MAIL_SHOW")
    restoreCombat()
    assert_eq(ok, true, "no error without a UI: " .. tostring(err))
end

return tests
