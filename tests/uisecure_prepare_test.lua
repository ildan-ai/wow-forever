-- Tests for the pre-combat warmup and the combat end handler:
-- PrepareSecure builds the host and the Bags pools ahead of any combat
-- so no secure pass ever structures a frame under lockdown, and
-- OnCombatEnd clears the pending flag and redraws the live view. The
-- behavior under test is added by another step, so these tests are
-- expected to FAIL until then.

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

-- Out of combat with no host: the warmup initialises the host once and
-- pools every live bag, and it must never lay out, hide or fill because
-- nothing is drawn yet.
function tests.PrepareSecureBuildsPoolsOutOfCombat(ns, assert_eq)
    withFixture(ns, false, false, function(calls, count)
        ns.UI.PrepareSecure()
        assert_eq(count("Init"), 1, "the host is initialised once")
        local pools = poolsIn(calls)
        assert_eq(#pools, 2, "one pool per live bag, no other bags")
        local bags = { [pools[1][2]] = true, [pools[2][2]] = true }
        local slots = { [pools[1][2]] = pools[1][3], [pools[2][2]] = pools[2][3] }
        assert_eq(bags[0] and bags[5], true, "backpack and reagent bag pooled")
        assert_eq(slots[0], 16, "backpack slot count")
        assert_eq(slots[5], 4, "reagent bag slot count")
        assert_eq(count("Place") + count("Hide") + count("Fill"), 0,
            "the warmup draws nothing itself")
    end)
end

-- In combat the secure template forbids all structure work, so the
-- warmup must be a full no-op rather than an error.
function tests.PrepareSecureDoesNothingInCombat(ns, assert_eq)
    withFixture(ns, true, false, function(calls)
        ns.UI.PrepareSecure()
        assert_eq(#calls, 0, "no Init, EnsurePool, Place, Hide or Fill in combat")
    end)
end

-- Without the Blizzard secure template the client layer cannot build a
-- host at all, so the warmup must quietly do nothing.
function tests.PrepareSecureNeedsTheBlizzardTemplate(ns, assert_eq)
    withFixture(ns, false, false, function(calls)
        -- Stand in for a client where the template check answers false.
        ns.Secure.Available = function() return false end
        ns.UI.PrepareSecure()
        assert_eq(#calls, 0, "no recorded call when the template is missing")
    end)
end

-- Out of combat with no host: combat ending clears the pending flag,
-- warms the pools, and then the redraw of the shown window places and
-- fills on the live Bags view.
function tests.OnCombatEndRefreshesTheWindowOutOfCombat(ns, assert_eq)
    withFixture(ns, false, false, function(calls, count)
        ns.UI.OnCombatEnd()
        assert_eq(count("Place"), 1, "one layout pass for the redraw")
        assert_eq(count("Fill") >= 1, true, "the saved item is filled into a cell")
    end)
end

-- Closing the window out of combat with a shown host must hide the
-- secure host exactly once, so no stale live buttons stay flagged as
-- shown after the window is gone.
function tests.ClosingTheWindowOutOfCombatHidesTheHost(ns, assert_eq)
    withFixture(ns, false, true, function(calls, count)
        ns.UI.ReleaseSecureHost()
        assert_eq(count("Hide"), 1, "the host is hidden once")
        assert_eq(#calls, 1, "hiding is the only secure call")
    end)
end

-- Closing the window in combat must leave the host in place, because
-- hiding under lockdown is forbidden and combat end releases it instead.
function tests.ClosingTheWindowInCombatLeavesTheHost(ns, assert_eq)
    withFixture(ns, true, true, function(calls)
        ns.UI.ReleaseSecureHost()
        assert_eq(#calls, 0, "no secure call while the lockdown is active")
    end)
end

-- Closing the window when the host is not shown must record nothing,
-- because there is no stale shown state to clear.
function tests.ClosingTheWindowWithoutAHostDoesNothing(ns, assert_eq)
    withFixture(ns, false, false, function(calls)
        ns.UI.ReleaseSecureHost()
        assert_eq(#calls, 0, "no secure call when nothing is shown")
    end)
end

return tests
