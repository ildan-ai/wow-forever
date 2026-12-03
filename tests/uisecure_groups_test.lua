-- Tests for UI.LiveGroups, the pure bag group planner. LiveGroups reads
-- ns.Secure.BagIDs and ns.Secure.PoolSize, so both files are loaded first,
-- and every test compares the returned list field by field.
local ns = ...
local tests = {}

-- Load Secure.lua once and hang its API on the shared namespace, exactly
-- like tests/secure_test.lua, because LiveGroups reads it at call time.
local function loadSecure()
    if ns.Secure then
        return
    end
    local chunk = loadfile("MehloBags/Secure.lua")
    assert(chunk, "cannot load MehloBags/Secure.lua")
    chunk("MehloBags", ns)
    assert(type(ns.Secure) == "table", "Secure.lua did not define ns.Secure")
end

-- Permissive fake frame: every field is the fake itself and every call
-- returns the fake, so any load time frame build cannot fail.
local fakeFrame
fakeFrame = setmetatable({}, {
    __index = function() return fakeFrame end,
    __call = function() return fakeFrame end,
})

-- Load UI.lua once, only when the runner has not loaded it yet, with the
-- same stubs ensureUI uses in tests/ui_test.lua. Globals are restored
-- after the load so a sibling test that loaded UI.lua itself is untouched.
local function loadUI()
    if ns.UI then
        return
    end
    local saved = {
        CreateFrame = _G.CreateFrame,
        UISpecialFrames = _G.UISpecialFrames,
        SlashCmdList = _G.SlashCmdList,
        UIParent = _G.UIParent,
    }
    _G.CreateFrame = function() return fakeFrame end
    _G.UISpecialFrames = {}
    _G.SlashCmdList = {}
    _G.UIParent = {}
    local chunk = loadfile("MehloBags/UI.lua")
    assert(chunk, "cannot load MehloBags/UI.lua")
    chunk("MehloBags", ns)
    for name, value in pairs(saved) do _G[name] = value end
    assert(type(ns.UI) == "table", "UI.lua did not define ns.UI")
end

loadSecure()
loadUI()

-- Compares a group list field by field, so a mismatch names the exact
-- field that differs instead of failing on a whole table.
local function assertGroups(ns, assert_eq, got, want)
    assert_eq(#got, #want, "group count")
    for i = 1, #want do
        assert_eq(got[i] ~= nil, true, "group " .. i .. " present")
        assert_eq(got[i].group, want[i].group, "group " .. i .. " name")
        assert_eq(got[i].total, want[i].total, "group " .. i .. " total")
        assert_eq(#got[i].bags, #want[i].bags, "group " .. i .. " bag count")
        for j = 1, #want[i].bags do
            assert_eq(got[i].bags[j].bag, want[i].bags[j].bag,
                "group " .. i .. " bag " .. j .. " id")
            assert_eq(got[i].bags[j].slots, want[i].bags[j].slots,
                "group " .. i .. " bag " .. j .. " slots")
        end
        assert_eq(got[i].bags[#want[i].bags + 1], nil,
            "group " .. i .. " ends after its last bag")
    end
end

-- A callable wrapper so a table of slot counts can be passed where
-- LiveGroups expects a function.
local function slotsFnOf(slots)
    return function(bag) return slots[bag] end
end

function tests.LiveGroupsBagsListsSlotsPerBag(ns, assert_eq)
    local slotsFn = slotsFnOf({ [0] = 16, [1] = 0, [2] = 10, [5] = 4, [-1] = 2 })
    local groups = ns.UI.LiveGroups("Bags", slotsFn, false)
    assertGroups(ns, assert_eq, groups, {
        { group = "bags", bags = { { bag = 0, slots = 16 }, { bag = 2, slots = 10 } }, total = 26 },
        { group = "reagent", bags = { { bag = 5, slots = 4 } }, total = 4 },
    })
end

function tests.LiveGroupsKeyringOnlyWhenShown(ns, assert_eq)
    local slotsFn = slotsFnOf({ [0] = 16, [1] = 0, [2] = 10, [5] = 4, [-1] = 2 })
    local groups = ns.UI.LiveGroups("Bags", slotsFn, true)
    assertGroups(ns, assert_eq, groups, {
        { group = "bags", bags = { { bag = 0, slots = 16 }, { bag = 2, slots = 10 } }, total = 26 },
        { group = "reagent", bags = { { bag = 5, slots = 4 } }, total = 4 },
        { group = "keyring", bags = { { bag = -1, slots = 2 } }, total = 2 },
    })
    -- Only the boolean true counts, so a truthy string hides the keyring.
    groups = ns.UI.LiveGroups("Bags", slotsFn, "yes")
    assertGroups(ns, assert_eq, groups, {
        { group = "bags", bags = { { bag = 0, slots = 16 }, { bag = 2, slots = 10 } }, total = 26 },
        { group = "reagent", bags = { { bag = 5, slots = 4 } }, total = 4 },
    })
end

-- The saved setting hides the keyring group for the Bags view even when
-- the caller asks for it, because the player's off beats the live probe.
-- ns.db is set before and restored after so the sibling tests are untouched.
function tests.LiveGroupsKeyringHiddenBySetting(ns, assert_eq)
    local slotsFn = slotsFnOf({ [0] = 16, [1] = 0, [2] = 10, [5] = 4, [-1] = 2 })
    local savedDb = ns.db
    ns.db = { version = 1, settings = { showKeyring = false } }
    local groups
    local ok, err = pcall(function()
        -- Only true would show the keyring, yet the setting hides it.
        groups = ns.UI.LiveGroups("Bags", slotsFn, true)
    end)
    ns.db = savedDb
    assert(ok, err)
    assertGroups(ns, assert_eq, groups, {
        { group = "bags", bags = { { bag = 0, slots = 16 }, { bag = 2, slots = 10 } }, total = 26 },
        { group = "reagent", bags = { { bag = 5, slots = 4 } }, total = 4 },
    })
end

-- Without a saved off, today's rule stands: the keyring appears only
-- when the third argument is exactly true, whatever the db says.
function tests.LiveGroupsKeyringFollowsTheArgumentWithoutTheSetting(ns, assert_eq)
    local slotsFn = slotsFnOf({ [0] = 16, [-1] = 2 })
    local savedDb = ns.db

    ns.db = { version = 1, settings = { showKeyring = true } }
    local shown = ns.UI.LiveGroups("Bags", slotsFn, true)
    local hidden = ns.UI.LiveGroups("Bags", slotsFn, "yes")
    ns.db = savedDb
    assertGroups(ns, assert_eq, shown, {
        { group = "bags", bags = { { bag = 0, slots = 16 } }, total = 16 },
        { group = "keyring", bags = { { bag = -1, slots = 2 } }, total = 2 },
    })
    assert_eq(#hidden, 1, "a truthy string still hides the keyring")
    assert_eq(hidden[1].group, "bags", "only the bags group remains")

    ns.db = nil
    shown = ns.UI.LiveGroups("Bags", slotsFn, true)
    hidden = ns.UI.LiveGroups("Bags", slotsFn, false)
    ns.db = savedDb
    assert_eq(#shown, 2, "no db: the keyring shows when the argument is true")
    assert_eq(shown[2].group, "keyring", "the keyring group")
    assert_eq(#hidden, 1, "no db: the argument false hides the keyring")

    ns.db = { version = 1, settings = {} }
    shown = ns.UI.LiveGroups("Bags", slotsFn, true)
    ns.db = savedDb
    assert_eq(#shown, 2, "a settings table without the field keeps today's behavior")
    assert_eq(shown[2].group, "keyring", "the keyring group")
end

function tests.LiveGroupsBankIsOneGroup(ns, assert_eq)
    local slotsFn = slotsFnOf({ [6] = 98, [7] = 0, [8] = 98 })
    local groups = ns.UI.LiveGroups("Bank", slotsFn, false)
    assertGroups(ns, assert_eq, groups, {
        { group = "bank", bags = { { bag = 6, slots = 98 }, { bag = 8, slots = 98 } }, total = 196 },
    })
end

function tests.LiveGroupsOtherViewsAndJunk(ns, assert_eq)
    local slotsFn = slotsFnOf({ [0] = 16, [5] = 4 })
    -- Mail is not a live bag view, so nothing is planned.
    assertGroups(ns, assert_eq, ns.UI.LiveGroups("Mail", slotsFn, false), {})
    -- A nil view plans nothing either.
    assertGroups(ns, assert_eq, ns.UI.LiveGroups(nil, slotsFn, false), {})
    -- A slotsFn that never returns a number counts every bag as empty,
    -- so every group drops out and the list is empty.
    assertGroups(ns, assert_eq, ns.UI.LiveGroups("Bags", function() return "x" end, false), {})
    assertGroups(ns, assert_eq, ns.UI.LiveGroups("Bags", function() return nil end, false), {})
end

return tests
