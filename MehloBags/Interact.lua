local _, ns = ...

-- With the "Open instead of default bags" setting on, opening a mailbox,
-- vendor, bank or auction house shows Mehlo Bags in place of Blizzard's
-- bags. The addon listens to the interaction events instead of hooking
-- Blizzard's bag functions or registering on Blizzard's bag callbacks,
-- because the events say exactly which interaction happened and have
-- matching close events.
-- After the window opens, Blizzard's bag frames are parked off screen
-- (see BlizzardBags.lua), because running Blizzard's bag code from addon
-- code taints Blizzard's bag fields and the game then blocks item right
-- clicks; an already open window parks them too. On the close event the
-- park is lifted one frame later, so Blizzard has closed its own bags first.

local Interact = {}
ns.Interact = Interact

local OPEN = {
    MAIL_SHOW = { reason = "mail", view = "Bags" },
    MERCHANT_SHOW = { reason = "merchant", view = "Bags" },
    BANKFRAME_OPENED = { reason = "bank", view = "Bags" },
    AUCTION_HOUSE_SHOW = { reason = "auction", view = "Bags" },
}

local CLOSE = {
    AUCTION_HOUSE_CLOSED = "auction",
    MAIL_CLOSED = "mail",
    MERCHANT_CLOSED = "merchant",
    BANKFRAME_CLOSED = "bank",
}

-- The Forever client never sends MAIL_CLOSED. Closing a mailbox sends only
-- the generic hide event, with the mail interaction type as its argument.
local INTERACTION_HIDE = "PLAYER_INTERACTION_MANAGER_FRAME_HIDE"
local MAIL_INTERACTION = _G.Enum ~= nil and _G.Enum.PlayerInteractionType ~= nil
    and _G.Enum.PlayerInteractionType.MailInfo or 17

local EVENTS = {
    "MAIL_SHOW",
    "MERCHANT_SHOW",
    "BANKFRAME_OPENED",
    "MAIL_CLOSED",
    "MERCHANT_CLOSED",
    "BANKFRAME_CLOSED",
    "AUCTION_HOUSE_SHOW",
    "AUCTION_HOUSE_CLOSED",
    INTERACTION_HIDE,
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
            and ctx.inCombat ~= true then
            -- An already open window still parks Blizzard's bags: the
            -- player opened it themselves, so only the park runs.
            if ctx.shown == true then
                return { action = "park", reason = open.reason }
            end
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

-- The replace setting means Mehlo Bags stands in for Blizzard's bags, so
-- after the window opens Blizzard's bag frames are parked off screen
-- instead of being closed through Blizzard's bag functions. Park only
-- when this addon actually opened the window.
local function scheduleBlizzardUnpark(reason)
    if ns.BlizzardBags == nil then
        return
    end
    local timer = _G.C_Timer
    if timer == nil or type(timer.After) ~= "function" then
        ns.BlizzardBags.Unpark(reason)
        return
    end
    -- One frame later, so Blizzard has closed its own bags first.
    timer.After(0, function()
        ns.BlizzardBags.Unpark(reason)
    end)
end

-- Event wiring: build the context at event time, because the flags must
-- reflect the moment the interaction happened, not a later one.
local function handleEvent(_, event, interaction)
    if ns.UI == nil then
        return
    end
    if event == INTERACTION_HIDE then
        if interaction ~= MAIL_INTERACTION then
            return
        end
        event = "MAIL_CLOSED"
    end
    -- Every close event lifts the park, no matter whether Plan returns
    -- anything: the player may have closed Mehlo Bags first, or be in
    -- combat, and Blizzard's bags must be free either way.
    if CLOSE[event] ~= nil then
        scheduleBlizzardUnpark(CLOSE[event])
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
        if opened == true and ns.BlizzardBags ~= nil then
            ns.BlizzardBags.Park(plan.reason)
        end
    elseif plan.action == "park" then
        -- The player opened the window themselves, so openedFor stays
        -- whatever it was and the close event must not close it.
        if ns.BlizzardBags ~= nil then
            ns.BlizzardBags.Park(plan.reason)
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
