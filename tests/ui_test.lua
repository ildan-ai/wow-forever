-- Tests for AltInventory/UI.lua. The pure helpers run directly; the frame
-- build is exercised once with a permissive fake frame, because the real
-- build must be deferred until the first Toggle.
local ns = ...
local tests = {}

-- Permissive fake frame: every field (a child like .Inset or a method) is the
-- fake itself, and calling it returns the fake, so frame:Method() and
-- frame.Child:Method() both work.
local fakeFrame
fakeFrame = setmetatable({}, {
    __index = function() return fakeFrame end,
    __call = function() return fakeFrame end,
})

-- Load UI.lua once, only if the runner has not loaded it yet, and only after
-- stubbing every global the file touches at load time.
local function ensureUI()
    if ns.UI then
        return
    end
    _G.CreateFrame = function() return fakeFrame end
    _G.UISpecialFrames = {}
    _G.SlashCmdList = {}
    _G.UIParent = {}
    local chunk = loadfile("AltInventory/UI.lua")
    assert(chunk, "cannot load AltInventory/UI.lua")
    chunk("AltInventory", ns)
    assert(type(ns.UI) == "table", "UI.lua did not define ns.UI")
end

ensureUI()

function tests.GridPositionLaysOutRowsOfEight(ns, assert_eq)
    local x, y = ns.UI.GridPosition(1, 8, 37)
    assert_eq(x, 0, "first button x")
    assert_eq(y, 0, "first button y")
    x, y = ns.UI.GridPosition(8, 8, 37)
    assert_eq(x, 259, "eighth button x")
    assert_eq(y, 0, "eighth button y")
    x, y = ns.UI.GridPosition(9, 8, 37)
    assert_eq(x, 0, "ninth button wraps to column 1")
    assert_eq(y, -37, "ninth button wraps to row 2")
end

function tests.EmptyMessageChoosesBySeenFlags(ns, assert_eq)
    local unseen = { bankSeen = false, mailSeen = false }
    assert_eq(ns.UI.EmptyMessage("Bank", unseen),
        "Visit the bank on this character to record it.", "unseen bank")
    assert_eq(ns.UI.EmptyMessage("Mail", unseen),
        "Open the mailbox on this character to record it.", "unseen mail")
    local seen = { bankSeen = true, mailSeen = true }
    assert_eq(ns.UI.EmptyMessage("Bank", seen), nil, "seen bank, no items")
    assert_eq(ns.UI.EmptyMessage("Mail", seen), nil, "seen mail, no items")
    assert_eq(ns.UI.EmptyMessage("Bags", unseen), nil, "bags never needs a message")
end

function tests.LastSeenTextCoversNowNeverAndStamps(ns, assert_eq)
    assert_eq(ns.UI.LastSeenText(nil, true, nil), "now", "current character")
    assert_eq(ns.UI.LastSeenText({ lastSeen = 0 }, false, nil), "never", "never seen")
    local seenFormat, seenStamp
    local function dateFn(format, stamp)
        seenFormat = format
        seenStamp = stamp
        return "2026-11-27 09:30"
    end
    assert_eq(ns.UI.LastSeenText({ lastSeen = 1234567 }, false, dateFn),
        "2026-11-27 09:30", "stamped")
    assert_eq(seenFormat, "%Y-%m-%d %H:%M", "date format")
    assert_eq(seenStamp, 1234567, "stamp forwarded")
end

function tests.RefreshIfShownDoesNothingBeforeFrameExists(ns, assert_eq)
    -- Runs before the Toggle test, so the frame has never been built.
    assert_eq(type(ns.UI.RefreshIfShown), "function", "helper exists on ns.UI")
    ns.UI.RefreshIfShown()
    assert_eq(_G.AltInventoryFrame, nil, "call stayed a no-op before the build")
end

function tests.ToggleDefersTheFrameBuild(ns, assert_eq)
    assert_eq(_G.AltInventoryFrame, nil, "no frame at load time")
    ns.UI.Toggle()
    assert_eq(_G.AltInventoryFrame, fakeFrame, "first Toggle builds the frame")
    assert_eq(_G.UISpecialFrames[1], "AltInventoryFrame", "frame is escapable")
    assert_eq(_G.SLASH_ALTINVENTORY1, "/ai", "slash command")
    assert_eq(_G.SlashCmdList.ALTINVENTORY, ns.UI.Toggle, "slash handler")
    assert_eq(_G.BINDING_HEADER_ALTINVENTORY, "AltInventory", "binding header")
    assert_eq(_G.BINDING_NAME_ALTINVENTORY_TOGGLE, "Toggle AltInventory", "binding name")
    assert_eq(_G.AltInventory_Toggle, ns.UI.Toggle, "binding global")
    assert_eq(_G.AltInventory_OnCompartmentClick, _G.AltInventory_Toggle, "compartment global")
end

return tests
