-- Tests for Scan behaviors the main suite does not cover yet: the
-- bank-open flag and the secure button preparation on login.
local tests = {}

-- Stub just the client globals the scanner reads for the current
-- character, run fn, then put the globals back (nil originals too) so
-- other tests see a clean world.
local function withClient(fn)
    local names = { "C_Container", "C_Timer", "UnitGUID", "UnitName", "UnitClass",
        "UnitLevel", "UnitRace", "GetRealZoneText",
        "GetMoney", "time", "GetInventoryItemID", "GetInventoryItemLink" }
    local saved = {}
    for _, name in ipairs(names) do
        saved[name] = _G[name]
    end
    _G.C_Container = {
        GetContainerNumSlots = function(bagID)
            return bagID == 0 and 2 or 0
        end,
        GetContainerItemInfo = function(bagID, slot)
            if bagID == 0 and slot == 1 then
                return { itemID = 2320, stackCount = 5, hyperlink = "[Linen Cloth]" }
            end
        end,
    }
    -- After runs its callback immediately so the delayed bag read and
    -- the UI refresh land inside the test.
    _G.C_Timer = { After = function(_, callback) callback() end }
    _G.UnitGUID = function() return "guid-rogue" end
    _G.UnitName = function() return "Mehl", "Oa" end
    _G.UnitClass = function() return "Rogue", "ROGUE" end
    _G.UnitLevel = function() return 70 end
    _G.UnitRace = function() return "Scourge", "SCOURGE" end
    _G.GetRealZoneText = function() return "Dalaran" end
    _G.GetMoney = function() return 0 end
    _G.time = function() return 500 end
    _G.GetInventoryItemID = function() return nil end
    _G.GetInventoryItemLink = function() return nil end
    local ok, err = pcall(fn)
    for _, name in ipairs(names) do
        _G[name] = saved[name]
    end
    assert(ok, err)
end

-- The bank-open flag must track the bank frame events, and each open or
-- close must redraw the window exactly once.
function tests.BankOpenStateFollowsTheBankFrameEvents(ns, assert_eq)
    -- No timer so the delayed bank read cannot add extra refreshes.
    local savedTimer = _G.C_Timer
    _G.C_Timer = nil
    local savedUI = ns.UI
    local refreshes = 0
    ns.UI = { RefreshIfShown = function() refreshes = refreshes + 1 end }
    local ok, err = pcall(function()
        assert_eq(ns.Scan.IsBankOpen(), false, "bank closed at start")
        ns.scanWiring.scripts.OnEvent(nil, "BANKFRAME_OPENED")
        assert_eq(ns.Scan.IsBankOpen(), true, "bank open after BANKFRAME_OPENED")
        assert_eq(refreshes, 1, "one refresh on open")
        ns.scanWiring.scripts.OnEvent(nil, "BANKFRAME_CLOSED")
        assert_eq(ns.Scan.IsBankOpen(), false, "bank closed after BANKFRAME_CLOSED")
        assert_eq(refreshes, 2, "second refresh on close")
    end)
    _G.C_Timer = savedTimer
    ns.UI = savedUI
    assert(ok, err)
end

-- On PLAYER_ENTERING_WORLD the secure buttons must be prepared after the
-- bag read, so Blizzard-template pools exist before any combat.
function tests.EnteringWorldPreparesTheSecureButtonsAfterTheBagRead(ns, assert_eq)
    withClient(function()
        ns.db = { version = 1, characters = {} }
        local calls = 0
        -- What the saved data looked like at the moment of the call.
        local sawCount = nil
        local savedUI = ns.UI
        ns.UI = {
            RefreshIfShown = function() end,
            PrepareSecure = function()
                calls = calls + 1
                local record = ns.db.characters["guid-rogue"]
                sawCount = record ~= nil and record.bags[2320]
            end,
        }
        local ok, err = pcall(function()
            ns.scanWiring.scripts.OnEvent(nil, "PLAYER_ENTERING_WORLD")
            assert_eq(calls, 1, "PrepareSecure ran exactly once")
            assert_eq(sawCount, 5, "PrepareSecure saw the bag read result")
        end)
        ns.UI = savedUI
        assert(ok, err)
    end)
end

return tests
