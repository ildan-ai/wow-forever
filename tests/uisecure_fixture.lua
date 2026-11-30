-- Test-only helper that installs the full UI plus Secure fixture: the same
-- global stubs tests.UIDrawsItemButtons uses, plus a recording Secure whose
-- pure helpers still answer for real. The client layer needs real frames,
-- so recorders stand in for Init, EnsurePool, Place, Hide and Fill and the
-- tests watch the call log instead. Loaded with
-- `local withFixture = loadfile("tests/uisecure_fixture.lua")()`; the chunk
-- returns the run function, not a test suite.

-- Runs body(calls, count, state) with everything stubbed, always restores,
-- and rethrows any error the body raised. inCombat seeds the lockdown
-- answer; hostShown seeds the recorded host state that Place and Hide
-- toggle; state.textures counts SetItemButtonTexture calls.
local function withFixture(ns, inCombat, hostShown, body)
    local state = { textures = 0 }
    local calls = {}
    local function count(name)
        local hits = 0
        for _, record in ipairs(calls) do
            if record[1] == name then
                hits = hits + 1
            end
        end
        return hits
    end

    -- Save ns fields before stubbing; the restore list below is explicit
    -- because a nil original must be written back, and pairs would skip it.
    local savedDb = ns.db
    local savedSecure = ns.Secure
    local names = { "C_Item", "UnitGUID", "SetItemButtonTexture", "SetItemButtonCount",
        "MoneyFrame_Update", "C_ClassColor", "C_Container", "InCombatLockdown",
        "ContainerFrameItemButtonMixin" }
    local saved = {}
    for _, name in ipairs(names) do saved[name] = _G[name] end

    -- Same stubs as tests.UIDrawsItemButtons, plus the container and combat
    -- answers the Secure client layer reads.
    _G.C_Item = {
        GetItemInfoInstant = function(itemID) return itemID, nil, nil, nil, 134400 end,
        GetItemInfo = function() return nil end,
    }
    _G.UnitGUID = function() return "guid-rogue" end
    _G.SetItemButtonTexture = function() state.textures = state.textures + 1 end
    _G.SetItemButtonCount = function() end
    _G.MoneyFrame_Update = function() end
    _G.C_ClassColor = { GetClassColor = function()
        return { WrapTextInColorCode = function(_, text) return text end }
    end }
    _G.C_Container = { GetContainerNumSlots = function(bag)
        return ({ [0] = 16, [5] = 4 })[bag] or 0
    end }
    _G.InCombatLockdown = function() return inCombat end
    _G.ContainerFrameItemButtonMixin = {}
    ns.db = { version = 1, settings = { showEmpty = false }, characters = { ["guid-rogue"] = {
        name = "Mehl", class = "ROGUE", money = 0, lastSeen = 0,
        bags = { [2581] = 33 }, bank = {}, mail = {}, equipped = {},
        -- group = "bags" is required: collectViewItems in MehloBags/UI.lua only
        -- counts items tagged with their group when drawing Bags view sections.
        bagItems = { { itemID = 2581, count = 33, link = "[Heavy Linen Bandage]", group = "bags" } },
        bankItems = {}, mailItems = {},
        bagSlots = { bags = 16, reagent = 4 },
    } } }

    -- A fresh module per run so no host state leaks between tests, then a
    -- copy of its API: the pure helpers keep answering, the frame layer is
    -- replaced by recorders that only track the host shown flag.
    local fresh = {}
    loadfile("MehloBags/Secure.lua")("MehloBags", fresh)
    local secure = {}
    for name, value in pairs(fresh.Secure) do secure[name] = value end
    secure.Available = function() return true end
    secure.HostShown = function() return hostShown end
    secure.Init = function(parent)
        calls[#calls + 1] = { "Init", parent } return {}
    end
    secure.EnsurePool = function(bag, slots)
        calls[#calls + 1] = { "EnsurePool", bag, slots }
        return 0
    end
    secure.Place = function(cells)
        calls[#calls + 1] = { "Place", #cells }
        hostShown = true
        return true
    end
    secure.Hide = function()
        calls[#calls + 1] = { "Hide" }
        hostShown = false
        return true
    end
    secure.Fill = function() calls[#calls + 1] = { "Fill" } return 0 end
    ns.Secure = secure

    local ok, err = pcall(body, calls, count, state)

    -- Leave the view the other tests expect, with the fixture still
    -- installed so SelectView runs against the same stubs.
    pcall(ns.UI.SelectView, "Bags")

    for _, name in ipairs(names) do _G[name] = saved[name] end
    ns.db = savedDb
    ns.Secure = savedSecure

    -- Rethrow after the restore so the failure still fails the test.
    if not ok then
        error(err, 0)
    end
end

return withFixture
