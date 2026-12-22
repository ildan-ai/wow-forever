-- Tests for the UI refresh path's Secure handoff: out of combat the
-- window builds host cells, in combat it defers or falls back, and the
-- grey note explains each choice. The behavior under test is added by
-- another step, so these tests are expected to FAIL until then.

local ns = ...
local tests = {}

-- ui_test.lua runs earlier (files are sorted) and has already built the
-- frame with its permissive fake, so the UI API must be present here.
assert(ns.UI, "ui_test loads UI first")
-- Fallback for a run where no frame exists yet: one Toggle builds it
-- before the fixture installs its recorders.
if _G.MehloBagsFrame == nil then
    ns.UI.Toggle()
end

local withFixture = loadfile("tests/uisecure_fixture.lua")()

-- All EnsurePool records, in call order; each is { "EnsurePool", bag, slots }.
local function poolsIn(calls)
    local pools = {}
    for _, record in ipairs(calls) do
        if record[1] == "EnsurePool" then
            pools[#pools + 1] = record
        end
    end
    return pools
end

-- The single Place record's cell count, or nil when none was recorded.
local function placeCells(calls)
    for _, record in ipairs(calls) do
        if record[1] == "Place" then
            return record[2]
        end
    end
    return nil
end

-- Out of combat with no host: the Bags view builds and fills the host for
-- every live bag, and the view-only drawing path draws nothing itself.
function tests.BagsViewOutOfCombatBuildsPlacesAndFills(ns, assert_eq)
    withFixture(ns, false, false, function(calls, count, state)
        ns.UI.SelectView("Bags")
        assert_eq(count("Init"), 1, "the host is initialised once")
        local pools = poolsIn(calls)
        assert_eq(#pools, 2, "one pool per live bag, no other bags")
        local bags = { [pools[1][2]] = true, [pools[2][2]] = true }
        local slots = { [pools[1][2]] = pools[1][3], [pools[2][2]] = pools[2][3] }
        assert_eq(bags[0] and bags[5], true, "backpack and reagent bag pooled")
        assert_eq(slots[0], 16, "backpack slot count")
        assert_eq(slots[5], 4, "reagent bag slot count")
        assert_eq(count("Place"), 1, "one layout pass")
        assert_eq(placeCells(calls), 20, "twenty cells for 16 plus 4 slots")
        assert_eq(count("Fill") >= 1, true, "the saved item is filled into a cell")
        assert_eq(state.textures, 0, "the view-only path drew nothing")
        assert_eq(ns.UI.SecureNote(), "", "no note when the host is up")
    end)
end

-- In combat with no host: the refresh cannot build anything, so it falls
-- back to drawing the one saved item view-only and says when actions
-- return. The fixture's fake frame answers IsShown with itself, so the UI
-- believes the window is shown while this runs.
function tests.CombatWithoutAHostFallsBackToViewButtons(ns, assert_eq)
    withFixture(ns, true, false, function(calls, count, state)
        ns.UI.SelectView("Bags")
        assert_eq(#calls, 0, "no Init, EnsurePool, Place, Hide or Fill in combat")
        assert_eq(state.textures, 1, "the one saved item drawn view-only")
        assert_eq(ns.UI.SecureNote(), "Bag actions return after combat",
            "the note explains the fallback")
    end)
end

-- In combat with a host already shown: layout and pools are frozen, but
-- fills into existing cells are allowed, so the content still updates.
function tests.CombatWithAHostOnlyFills(ns, assert_eq)
    withFixture(ns, true, true, function(calls, count, state)
        ns.UI.SelectView("Bags")
        assert_eq(count("Init") + count("EnsurePool") + count("Place") + count("Hide"), 0,
            "no host structure work while combat locks the frame")
        assert_eq(count("Fill") >= 1, true, "fills into the shown host still run")
        assert_eq(ns.UI.SecureNote(), "", "no note when the host answers")
    end)
end

-- In combat with a host: switching to a view that is not live must change
-- nothing at all and say the change is deferred until combat ends.
function tests.CombatWithAHostDefersAViewChange(ns, assert_eq)
    withFixture(ns, true, true, function(calls, count, state)
        ns.UI.SelectView("Mail")
        assert_eq(#calls, 0, "no recorded call while combat defers the switch")
        assert_eq(state.textures, 0, "the deferred view drew nothing")
        assert_eq(ns.UI.SecureNote(), "Views change after combat",
            "the note explains the deferral")
    end)
end

-- Out of combat with a host: selecting the non-live Mail view leaves the
-- Bags view, so the host is hidden exactly once and nothing is built.
function tests.LeavingTheLiveViewOutOfCombatHidesTheHost(ns, assert_eq)
    withFixture(ns, false, true, function(calls, count, state)
        ns.UI.SelectView("Mail")
        assert_eq(count("Hide"), 1, "one Hide for the leaving host")
        assert_eq(count("Place") + count("Fill"), 0,
            "nothing is placed or filled for the mail view")
        assert_eq(ns.UI.SecureNote(), "", "no note when the host answers")
    end)
end

-- Both live-view switch tests need the Bank view to be live, so they
-- stub the bank flag and a 98 slot bank bag on top of the fixture. Each
-- stub is saved and restored by the test in all cases, nil originals
-- included, so no answer leaks into another test.
local function stubLiveBank(ns, body)
    local savedIsBankOpen = ns.Scan and ns.Scan.IsBankOpen or nil
    local savedCContainer = _G.C_Container
    ns.Scan.IsBankOpen = function() return true end
    _G.C_Container = { GetContainerNumSlots = function(bag)
        return ({ [0] = 16, [5] = 4, [6] = 98 })[bag] or 0
    end }

    -- pcall so the restores run even when an assertion fails; the error
    -- is rethrown afterwards so the failure still fails the test.
    local ok, err = pcall(body)
    ns.Scan.IsBankOpen = savedIsBankOpen
    _G.C_Container = savedCContainer
    if not ok then
        error(err, 0)
    end
end

-- With the Bags buttons on screen, a view change to the live Bank view
-- in combat must not be treated as a fill: the fill path never
-- repositions buttons, so the Bank view would keep the Bags buttons.
-- The whole refresh must be deferred instead, and the note must say so.
-- Expected to FAIL until the UI step lands, because the plan returns
-- fill for a live view over a shown host.
function tests.CombatSwitchBetweenLiveViewsDefers(ns, assert_eq)
    withFixture(ns, false, false, function(calls, count, state)
        stubLiveBank(ns, function()
            -- Out of combat, so the fixture's Place runs and the host is
            -- now shown with the Bags layout.
            ns.UI.SelectView("Bags")
            -- Combat starts only after the Bags build, so the switch to
            -- Bank is what hits the locked refresh.
            _G.InCombatLockdown = function() return true end
            -- Only the switch's calls may remain, so the log starts empty.
            for i = #calls, 1, -1 do calls[i] = nil end
            ns.UI.SelectView("Bank")
            assert_eq(#calls, 0,
                "no Init, EnsurePool, Place, Fill or Hide while combat defers the switch")
            assert_eq(ns.UI.SecureNote(), "Views change after combat",
                "the note explains the deferral")
        end)
    end)
end

-- The same switch out of combat must re-place the host for the new
-- view: the bank bag is live with 98 slots, so one Place carries those
-- cells and the host is never hidden, because the window keeps it.
function tests.SwitchBetweenLiveViewsOutOfCombatReplaces(ns, assert_eq)
    withFixture(ns, false, false, function(calls, count, state)
        stubLiveBank(ns, function()
            ns.UI.SelectView("Bags")
            -- Only the switch's calls may remain, so the log starts empty.
            for i = #calls, 1, -1 do calls[i] = nil end
            ns.UI.SelectView("Bank")
            assert_eq(count("Place"), 1, "exactly one Place for the bank layout")
            assert_eq(placeCells(calls), 98, "98 cells for the live bank bag")
            assert_eq(count("Hide"), 0, "the host is re-placed, not hidden")
            assert_eq(ns.UI.SecureNote(), "", "no note when the host answers")
        end)
    end)
end

-- Searching is always view-only: it would be driven through the context
-- path, which the fixture's fake cannot reach, so it is not tested here.

-- With no host in combat the All view falls back to pooled view-only
-- buttons, so the logged-in character's bag entry must ask for its own
-- slot's cooldown.
function tests.AllViewShowsTheCooldownOfABagItem(ns, assert_eq)
    withFixture(ns, true, false, function()
        local entry = ns.db.characters["guid-rogue"].bagItems[1]
        entry.bag, entry.slot = 0, 3
        local shown = {}
        ns.Secure.ShowCooldown = function(_, bag, slot)
            if bag ~= nil then
                shown[#shown + 1] = { bag, slot }
            end
        end
        ns.UI.SelectView("all")
        assert_eq(#shown, 1, "one live cooldown asked for")
        assert_eq(shown[1][1], 0, "the item's bag")
        assert_eq(shown[1][2], 3, "the item's slot")
    end)
end

return tests
