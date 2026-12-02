local _, ns = ...

-- With the "Open instead of default bags" setting on, opening a mailbox,
-- vendor, bank or auction house shows Mehlo Bags in place of Blizzard's
-- bags. The addon
-- listens to the interaction events instead of hooking Blizzard's bag
-- functions or registering on Blizzard's bag callbacks, because the events
-- say exactly which interaction happened and have matching close events.
-- After the window opens, one plain public call closes whatever Blizzard
-- opened for the same stop (see scheduleBlizzardClose).

local Interact = {}
ns.Interact = Interact

local OPEN = {
    MAIL_SHOW = { reason = "mail", view = "Bags" },
    MERCHANT_SHOW = { reason = "merchant", view = "Bags" },
    BANKFRAME_OPENED = { reason = "bank", view = "Bank" },
    AUCTION_HOUSE_SHOW = { reason = "auction", view = "Bags" },
}

local CLOSE = {
    AUCTION_HOUSE_CLOSED = "auction",
    MAIL_CLOSED = "mail",
    MERCHANT_CLOSED = "merchant",
    BANKFRAME_CLOSED = "bank",
}

local EVENTS = {
    "MAIL_SHOW",
    "MERCHANT_SHOW",
    "BANKFRAME_OPENED",
    "MAIL_CLOSED",
    "MERCHANT_CLOSED",
    "BANKFRAME_CLOSED",
    "AUCTION_HOUSE_SHOW",
    "AUCTION_HOUSE_CLOSED",
}

-- AUCTION_HOUSE_SHOW and AUCTION_HOUSE_CLOSED are registered through pcall,
-- because registering an event the client does not know raises an error, and
-- the auction close event is unverified on the Forever client. The other
-- events are known and stay unwrapped.
local OPTIONAL = {
    AUCTION_HOUSE_SHOW = true,
    AUCTION_HOUSE_CLOSED = true,
}

-- Pure: the event list, as a fresh copy each call so callers cannot
-- mutate the wiring's source list.
function Interact.Events()
    local events = {}
    for index = 1, #EVENTS do
        events[#events + 1] = EVENTS[index]
    end
    return events
end

-- Pure: decide what an interaction event means from the context captured
-- at event time. Returns nil for anything that must not act.
function Interact.Plan(event, ctx)
    if type(ctx) ~= "table" then
        return nil
    end
    local open = OPEN[event]
    if open then
        -- Only the boolean true counts: a truthy string must not open.
        if ctx.replace == true and ctx.available == true
            and ctx.inCombat ~= true and ctx.shown ~= true then
            return { action = "open", reason = open.reason, view = open.view }
        end
        return nil
    end
    local reason = CLOSE[event]
    if reason then
        -- Close only what this addon itself opened.
        if ctx.openedFor ~= reason then
            return nil
        end
        -- Closing protected frames in combat is deferred instead.
        if ctx.inCombat == true then
            return { action = "closeLater", reason = reason }
        end
        return { action = "close", reason = reason }
    end
    return nil
end

-- Pure: decide whether Blizzard's bags should be closed from the context
-- captured at close time. Returns false for anything that must not act.
function Interact.ShouldCloseBlizzard(ctx)
    if type(ctx) ~= "table" then
        return false
    end
    return ctx.replace == true and ctx.inCombat ~= true
        and ctx.bagsOpen == true and ctx.openedFor ~= nil
        and ctx.openedFor == ctx.reason
end

-- The replace setting means Mehlo Bags stands in for Blizzard's bags, so
-- after the window opens one plain public call closes whatever Blizzard
-- opened for the same stop. It runs on the next frame because Blizzard's
-- own handler may open its bags after ours. Nothing is hooked, replaced
-- or SetScript'd. The call is skipped in combat, when the window is no
-- longer the one this stop opened, and when no Blizzard bag is open.
local function scheduleBlizzardClose(reason)
    local timer = _G.C_Timer
    if timer == nil or type(timer.After) ~= "function" then
        return
    end
    timer.After(0, function()
        local ctx = {
            replace = ns.db ~= nil and type(ns.db.settings) == "table" and ns.db.settings.replaceBags == true,
            inCombat = _G.InCombatLockdown ~= nil and _G.InCombatLockdown() == true,
            openedFor = ns.UI ~= nil and ns.UI.OpenedFor() or nil,
            reason = reason,
            bagsOpen = _G.IsAnyBagOpen ~= nil and _G.IsAnyBagOpen() == true,
        }
        if Interact.ShouldCloseBlizzard(ctx) and type(_G.CloseAllBags) == "function" then
            _G.CloseAllBags()
        end
    end)
end

-- Event wiring: build the context at event time, because the flags must
-- reflect the moment the interaction happened, not a later one.
local function handleEvent(_, event)
    if ns.UI == nil then
        return
    end
    local ctx = {
        replace = ns.db ~= nil and type(ns.db.settings) == "table" and ns.db.settings.replaceBags == true,
        available = ns.Secure ~= nil and ns.Secure.Available() == true,
        inCombat = _G.InCombatLockdown ~= nil and _G.InCombatLockdown() == true,
        shown = ns.UI.IsShown() == true,
        openedFor = ns.UI.OpenedFor() or nil,
    }
    local plan = Interact.Plan(event, ctx)
    if plan == nil then
        return
    end
    if plan.action == "open" then
        local opened = ns.UI.OpenFor(plan.reason, plan.view)
        if opened == true then
            scheduleBlizzardClose(plan.reason)
        end
    elseif plan.action == "close" then
        ns.UI.CloseFor(plan.reason)
    elseif plan.action == "closeLater" then
        ns.UI.CloseWhenOutOfCombat(plan.reason)
    end
end

local frame = CreateFrame("Frame")
local events = Interact.Events()
for index = 1, #events do
    if OPTIONAL[events[index]] then
        pcall(frame.RegisterEvent, frame, events[index])
    else
        frame:RegisterEvent(events[index])
    end
end
frame:SetScript("OnEvent", handleEvent)
