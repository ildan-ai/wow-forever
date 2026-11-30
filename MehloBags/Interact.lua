local _, ns = ...

-- With the "Open instead of default bags" setting on, opening a mailbox,
-- vendor or bank shows Mehlo Bags too. The addon listens to the
-- interaction events instead of hooking Blizzard's bag functions or
-- registering on Blizzard's bag callbacks, because the events say exactly
-- which interaction happened and have matching close events, and the
-- window opens beside Blizzard's bags: closing Blizzard's bags from addon
-- code would run Blizzard's container code from tainted execution, so
-- nothing of Blizzard's is closed, hooked or replaced.

local Interact = {}
ns.Interact = Interact

local OPEN = {
    MAIL_SHOW = { reason = "mail", view = "Bags" },
    MERCHANT_SHOW = { reason = "merchant", view = "Bags" },
    BANKFRAME_OPENED = { reason = "bank", view = "Bank" },
}

local CLOSE = {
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
        ns.UI.OpenFor(plan.reason, plan.view)
    elseif plan.action == "close" then
        ns.UI.CloseFor(plan.reason)
    elseif plan.action == "closeLater" then
        ns.UI.CloseWhenOutOfCombat(plan.reason)
    end
end

local frame = CreateFrame("Frame")
local events = Interact.Events()
for index = 1, #events do
    frame:RegisterEvent(events[index])
end
frame:SetScript("OnEvent", handleEvent)
