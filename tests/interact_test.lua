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
    ui.openResult = nil
    ui.OpenFor = function(reason, view)
        recording[#recording + 1] = { "OpenFor", reason, view }
        return ui.openResult
    end
    ui.CloseFor = function(reason)
        recording[#recording + 1] = { "CloseFor", reason }
    end
    ui.CloseWhenOutOfCombat = function(reason)
        recording[#recording + 1] = { "CloseWhenOutOfCombat", reason }
    end
    return ui
end

-- Load Interact.lua into a fresh table. Saves and restores _G.CreateFrame
-- around the chunk, records the registered events and the OnEvent handler,
-- and returns the fresh ns, the events, the handler and the recording list.
-- An optional BlizzardBags stub hangs on the ns so the park wiring can be
-- observed.
local function load(withUI, failOn, blizzardBags)
    local savedCreate = _G.CreateFrame
    local events = {}
    local handlers = {}
    _G.CreateFrame = function()
        return {
            RegisterEvent = function(_, event)
                if failOn and failOn[event] then
                    error("Attempt to register unknown event \"" .. event .. "\"")
                end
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
        BlizzardBags = blizzardBags,
    }
    local chunk = loadfile("MehloBags/Interact.lua")
    assert(chunk, "cannot load MehloBags/Interact.lua")
    chunk("MehloBags", mine)
    _G.CreateFrame = savedCreate
    return mine, events, handlers.OnEvent, recording
end

-- Fire the wiring's OnEvent handler the way WoW would.
local function fire(handler, event, ...)
    handler(nil, event, ...)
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
    assert_eq(plan.view, "Bags", "bank opens on the bags view")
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

function tests.PlanNeverOpensInCombat(ns, assert_eq)
    local mine = load(false)
    local ctx = { replace = true, available = true, inCombat = true, shown = false }
    assert_eq(mine.Interact.Plan("MERCHANT_SHOW", ctx), nil,
        "combat must not open")
end

function tests.PlanParksOverAnOpenWindow(ns, assert_eq)
    local mine = load(false)
    local ctx = { replace = true, available = true, inCombat = false, shown = true }
    local plan = mine.Interact.Plan("MAIL_SHOW", ctx)
    assert_eq(plan.action, "park", "mailbox parks over an open window")
    assert_eq(plan.reason, "mail", "mailbox park reason")
    plan = mine.Interact.Plan("MERCHANT_SHOW", ctx)
    assert_eq(plan.action, "park", "vendor parks over an open window")
    assert_eq(plan.reason, "merchant", "vendor park reason")
    plan = mine.Interact.Plan("BANKFRAME_OPENED", ctx)
    assert_eq(plan.action, "park", "bank parks over an open window")
    assert_eq(plan.reason, "bank", "bank park reason")
    plan = mine.Interact.Plan("AUCTION_HOUSE_SHOW", ctx)
    assert_eq(plan.action, "park", "auction parks over an open window")
    assert_eq(plan.reason, "auction", "auction park reason")
    assert_eq(mine.Interact.Plan("MAIL_SHOW",
        { replace = true, available = true, inCombat = true, shown = true }),
        nil, "combat must not park")
    assert_eq(mine.Interact.Plan("MAIL_SHOW",
        { replace = false, available = true, inCombat = false, shown = true }),
        nil, "replace off must not park")
    assert_eq(mine.Interact.Plan("MAIL_SHOW",
        { replace = true, available = false, inCombat = false, shown = true }),
        nil, "unavailable must not park")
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

function tests.EventsListsNineEvents(ns, assert_eq)
    local mine = load(false)
    local events = mine.Interact.Events()
    assert_eq(#events, 9, "nine events listed")
    local seen = {}
    for _, event in ipairs(events) do
        assert_eq(type(event), "string", "event name is a string")
        seen[event] = true
    end
    for _, event in ipairs({ "MAIL_SHOW", "MERCHANT_SHOW", "BANKFRAME_OPENED",
                             "MAIL_CLOSED", "MERCHANT_CLOSED", "BANKFRAME_CLOSED",
                             "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED",
                             "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" }) do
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

-- Stubs for the Blizzard-side bag globals: CloseAllBags and IsAnyBagOpen
-- count their calls, and C_Timer.After records its callbacks in afterCalls
-- as { delay = ..., fn = ... }.
local function stubBagGlobals()
    local saved = {
        timer = _G.C_Timer,
        close = _G.CloseAllBags,
        any = _G.IsAnyBagOpen,
    }
    local state = { afterCalls = {}, closeCalls = 0, anyCalls = 0 }
    _G.C_Timer = { After = function(delay, fn)
        state.afterCalls[#state.afterCalls + 1] = { delay = delay, fn = fn }
    end }
    _G.CloseAllBags = function()
        state.closeCalls = state.closeCalls + 1
    end
    _G.IsAnyBagOpen = function()
        state.anyCalls = state.anyCalls + 1
        return false
    end
    return state, saved
end

-- Assign the saved values back (nil stays nil).
local function restoreBagGlobals(saved)
    _G.C_Timer = saved.timer
    _G.CloseAllBags = saved.close
    _G.IsAnyBagOpen = saved.any
end

-- A recording BlizzardBags stub for the ns. The addon calls Park and
-- Unpark with a dot (ns.BlizzardBags.Park(reason)), so the stubs take the
-- reason as their only argument.
local function recordingBlizzardBags()
    local bags = { parked = {}, unparked = {} }
    bags.Park = function(reason)
        bags.parked[#bags.parked + 1] = reason
    end
    bags.Unpark = function(reason)
        bags.unparked[#bags.unparked + 1] = reason
    end
    return bags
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

function tests.HandlerOpensTheBagsViewAtTheBank(ns, assert_eq)
    stubCombat(false)
    local mine, _, handler, recording = load(true)
    mine.UI.shown = false
    fire(handler, "BANKFRAME_OPENED")
    restoreCombat()
    assert_eq(#recording, 1, "exactly one call recorded")
    assert_eq(recording[1][1], "OpenFor", "open call")
    assert_eq(recording[1][2], "bank", "bank reason")
    assert_eq(recording[1][3], "Bags", "bank opens on the bags view")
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

function tests.HandlerParksWhenTheWindowIsAlreadyShown(ns, assert_eq)
    stubCombat(false)
    local state, saved = stubBagGlobals()
    local mine, _, handler, recording = load(true, nil, recordingBlizzardBags())
    mine.UI.shown = true
    fire(handler, "MAIL_SHOW")
    restoreCombat()
    assert_eq(#recording, 0, "already shown records no OpenFor")
    assert_eq(#mine.BlizzardBags.parked, 1, "already shown parks once")
    assert_eq(mine.BlizzardBags.parked[1], "mail", "park reason")
    -- The player opened the window, so the close event must not close it.
    mine.UI.openedFor = nil
    fire(handler, "MAIL_CLOSED")
    assert_eq(#recording, 0, "unowned close records nothing")
    restoreBagGlobals(saved)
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


-- Interact must never call Blizzard's bag functions: running Blizzard's
-- bag code from addon code taints Blizzard's bag fields.
function tests.OpenAndEveryCloseNeverCallBlizzardsBagFunctions(ns, assert_eq)
    stubCombat(false)
    local state, saved = stubBagGlobals()
    local mine, _, handler = load(true)
    mine.UI.shown = false
    mine.UI.openResult = true
    fire(handler, "MAIL_SHOW")
    fire(handler, "MERCHANT_SHOW")
    fire(handler, "BANKFRAME_OPENED")
    fire(handler, "AUCTION_HOUSE_SHOW")
    mine.UI.openedFor = "mail"
    for _, event in ipairs({ "MAIL_CLOSED", "MERCHANT_CLOSED",
                             "BANKFRAME_CLOSED", "AUCTION_HOUSE_CLOSED" }) do
        fire(handler, event)
        for _, after in ipairs(state.afterCalls) do
            after.fn()
        end
    end
    restoreCombat()
    assert_eq(state.closeCalls, 0, "CloseAllBags never called")
    assert_eq(state.anyCalls, 0, "IsAnyBagOpen never called")
    restoreBagGlobals(saved)
end

function tests.SuccessfulOpenParksForTheReason(ns, assert_eq)
    stubCombat(false)
    local state, saved = stubBagGlobals()
    local mine, _, handler, recording = load(true, nil, recordingBlizzardBags())
    mine.UI.shown = false
    mine.UI.openResult = true
    fire(handler, "MAIL_SHOW")
    restoreCombat()
    assert_eq(#recording, 1, "the window opened")
    assert_eq(#mine.BlizzardBags.parked, 1, "one park call")
    assert_eq(mine.BlizzardBags.parked[1], "mail", "park reason")
    restoreBagGlobals(saved)
end

function tests.RefusedOpenDoesNotPark(ns, assert_eq)
    stubCombat(false)
    local state, saved = stubBagGlobals()
    local mine, _, handler = load(true, nil, recordingBlizzardBags())
    mine.UI.shown = false
    mine.UI.openResult = false
    fire(handler, "MAIL_SHOW")
    restoreCombat()
    assert_eq(#mine.BlizzardBags.parked, 0, "refused open parks nothing")
    restoreBagGlobals(saved)
end

function tests.EveryCloseEventUnparksOnAZeroDelay(ns, assert_eq)
    for _, close in ipairs({ { event = "MAIL_CLOSED", reason = "mail" },
                             { event = "MERCHANT_CLOSED", reason = "merchant" },
                             { event = "BANKFRAME_CLOSED", reason = "bank" },
                             { event = "AUCTION_HOUSE_CLOSED", reason = "auction" } }) do
        stubCombat(false)
        local state, saved = stubBagGlobals()
        local mine, _, handler = load(true, nil, recordingBlizzardBags())
        -- No tracked open: the player closed Mehlo Bags first, and the
        -- park is still lifted.
        mine.UI.openedFor = nil
        fire(handler, close.event)
        restoreCombat()
        assert_eq(#state.afterCalls, 1, close.reason .. " schedules one After")
        assert_eq(state.afterCalls[1].delay, 0, close.reason .. " unparks one frame later")
        state.afterCalls[1].fn()
        assert_eq(#mine.BlizzardBags.unparked, 1, close.reason .. " unparks")
        assert_eq(mine.BlizzardBags.unparked[1], close.reason, close.reason .. " unpark reason")
        restoreBagGlobals(saved)
    end
end

-- The Forever client never sends MAIL_CLOSED: closing a mailbox only sends
-- the generic hide event with the mail interaction type.
function tests.MailClosesOnTheInteractionHideEvent(ns, assert_eq)
    stubCombat(false)
    local state, saved = stubBagGlobals()
    local mine, _, handler, recording = load(true, nil, recordingBlizzardBags())
    mine.UI.openedFor = "mail"
    fire(handler, "PLAYER_INTERACTION_MANAGER_FRAME_HIDE", 17)
    restoreCombat()
    assert_eq(#recording, 1, "the window is closed")
    assert_eq(recording[1] and recording[1][1], "CloseFor", "close call")
    assert_eq(recording[1] and recording[1][2], "mail", "close reason")
    assert_eq(#state.afterCalls, 1, "one unpark scheduled")
    if state.afterCalls[1] ~= nil then
        state.afterCalls[1].fn()
    end
    assert_eq(mine.BlizzardBags.unparked[1], "mail", "unpark reason")
    restoreBagGlobals(saved)
end

function tests.OtherInteractionHidesDoNothing(ns, assert_eq)
    stubCombat(false)
    local state, saved = stubBagGlobals()
    local mine, _, handler, recording = load(true, nil, recordingBlizzardBags())
    mine.UI.openedFor = "mail"
    for _, interaction in ipairs({ 0, 5, 8, 21 }) do
        fire(handler, "PLAYER_INTERACTION_MANAGER_FRAME_HIDE", interaction)
    end
    fire(handler, "PLAYER_INTERACTION_MANAGER_FRAME_HIDE")
    restoreCombat()
    assert_eq(#recording, 0, "no close for another interaction")
    assert_eq(#state.afterCalls, 0, "no unpark for another interaction")
    restoreBagGlobals(saved)
end

function tests.UnparkIsDeferredInCombatAndWithoutATimer(ns, assert_eq)
    stubCombat(true)
    local state, saved = stubBagGlobals()
    local mine, _, handler = load(true, nil, recordingBlizzardBags())
    mine.UI.openedFor = "mail"
    fire(handler, "MAIL_CLOSED")
    restoreCombat()
    assert_eq(#state.afterCalls, 1, "the unpark is still scheduled in combat")
    -- Without C_Timer the unpark runs directly.
    _G.C_Timer = nil
    fire(handler, "MERCHANT_CLOSED")
    assert_eq(#mine.BlizzardBags.unparked, 1, "direct unpark without a timer")
    assert_eq(mine.BlizzardBags.unparked[1], "merchant", "direct unpark reason")
    restoreBagGlobals(saved)
end

function tests.PlanOpensAtTheAuctionHouse(ns, assert_eq)
    local mine = load(false)
    local ctx = { replace = true, available = true, inCombat = false, shown = false }
    local plan = mine.Interact.Plan("AUCTION_HOUSE_SHOW", ctx)
    assert_eq(plan.action, "open", "auction action")
    assert_eq(plan.reason, "auction", "auction reason")
    assert_eq(plan.view, "Bags", "auction view")
end

function tests.PlanDoesNotOpenAtTheAuctionHouseWhenBlocked(ns, assert_eq)
    local mine = load(false)
    assert_eq(mine.Interact.Plan("AUCTION_HOUSE_SHOW",
        { replace = false, available = true, inCombat = false, shown = false }),
        nil, "replace false must not open")
    assert_eq(mine.Interact.Plan("AUCTION_HOUSE_SHOW",
        { replace = true, available = true, inCombat = true, shown = false }),
        nil, "combat must not open")
    local parked = mine.Interact.Plan("AUCTION_HOUSE_SHOW",
        { replace = true, available = true, inCombat = false, shown = true })
    assert_eq(parked.action, "park", "already shown parks")
    assert_eq(parked.reason, "auction", "already shown park reason")
    assert_eq(mine.Interact.Plan("AUCTION_HOUSE_SHOW",
        { replace = true, available = false, inCombat = false, shown = false }),
        nil, "unavailable must not open")
end

function tests.PlanClosesTheAuctionHouseOpenOnly(ns, assert_eq)
    local mine = load(false)
    local plan = mine.Interact.Plan("AUCTION_HOUSE_CLOSED",
        { openedFor = "auction", inCombat = false })
    assert_eq(plan.action, "close", "matching open closes")
    assert_eq(plan.reason, "auction", "matching open reason")
    assert_eq(mine.Interact.Plan("AUCTION_HOUSE_CLOSED",
        { openedFor = "merchant", inCombat = false }), nil,
        "another reason must not close")
    assert_eq(mine.Interact.Plan("AUCTION_HOUSE_CLOSED",
        { openedFor = nil, inCombat = false }), nil,
        "no tracked open must not close")
    plan = mine.Interact.Plan("AUCTION_HOUSE_CLOSED",
        { openedFor = "auction", inCombat = true })
    assert_eq(plan.action, "closeLater", "combat defers the close")
    assert_eq(plan.reason, "auction", "deferred close reason")
end

function tests.HandlerOpensTheWindowAtTheAuctionHouse(ns, assert_eq)
    stubCombat(false)
    local mine, _, handler, recording = load(true)
    mine.UI.shown = false
    fire(handler, "AUCTION_HOUSE_SHOW")
    assert_eq(#recording, 1, "exactly one call recorded")
    assert_eq(recording[1][1], "OpenFor", "open call")
    assert_eq(recording[1][2], "auction", "auction reason")
    assert_eq(recording[1][3], "Bags", "bags view")
    mine.UI.openedFor = "auction"
    fire(handler, "AUCTION_HOUSE_CLOSED")
    restoreCombat()
    assert_eq(#recording, 2, "exactly two calls recorded")
    assert_eq(recording[2][1], "CloseFor", "close call")
    assert_eq(recording[2][2], "auction", "close reason")
end

function tests.AuctionEventRegistrationFailureIsContained(ns, assert_eq)
    local mine, events = load(true, { AUCTION_HOUSE_CLOSED = true })
    assert_eq(type(mine), "table", "loading did not raise")
    local seen = {}
    for _, event in ipairs(events) do
        seen[event] = true
    end
    for _, event in ipairs({ "AUCTION_HOUSE_SHOW", "MAIL_SHOW", "MERCHANT_SHOW",
                             "BANKFRAME_OPENED", "MAIL_CLOSED", "MERCHANT_CLOSED",
                             "BANKFRAME_CLOSED" }) do
        assert_eq(seen[event], true, event .. " still registered")
    end
    assert_eq(seen["AUCTION_HOUSE_CLOSED"], nil, "failed event not registered")
    -- Only the two auction events are wrapped: an unknown mail event raises.
    local savedCreate = _G.CreateFrame
    local ok = pcall(load, true, { MAIL_SHOW = true })
    _G.CreateFrame = savedCreate
    assert_eq(ok, false, "non-wrapped failure raises")
end

return tests
