-- Tests for Secure.Place and Secure.Hide against the fake client
-- globals in tests/secure_fakes.lua. Each run loads a fresh module, so
-- host and pool state never leak between tests.
local ns = ...

local fakes = loadfile("tests/secure_fakes.lua")()

local tests = {}

-- Build the host and a three slot pool for bag 0, then return the host
-- and the three buttons in slot order. The host comes from SetAllPoints
-- and the buttons from their SetID records, because CreateFrame log
-- entries do not keep the frames they returned.
local function hostAndPool(env)
    env.secure.Init({})
    env.secure.EnsurePool(0, 3)
    local host = env.calls("SetAllPoints")[1].frame
    local ids = env.calls("SetID")
    return host, ids[2].frame, ids[3].frame, ids[4].frame
end

function tests.PlaceAndHideDoNothingInCombat(ns, assert_eq)
    fakes.run(function(env)
        env.combat = false
        hostAndPool(env)
        -- One successful Place first, so there is placed state that
        -- combat must leave untouched.
        assert_eq(env.secure.Place(
            { { bag = 0, slot = 1 }, { bag = 0, slot = 2 } },
            {}, function(index) return index * 10, index end), true,
            "the first Place succeeds out of combat")
        assert_eq(env.secure.HostShown(), true, "the host is shown")

        env.combat = true
        env.clear()

        -- Combat lockdown forbids re-anchoring and hiding, so both
        -- calls must report that they did nothing.
        assert_eq(env.secure.Place(
            { { bag = 0, slot = 1 } }, {}, function() return 0, 0 end),
            false, "Place does nothing in combat")
        assert_eq(env.secure.Hide(), false, "Hide does nothing in combat")
        assert_eq(env.secure.HostShown(), true, "the host stays shown")
        assert_eq(#env.log, 0, "zero calls on any frame in combat")
    end)
end

function tests.PlaceAnchorsShowsAndHidesTheRest(ns, assert_eq)
    fakes.run(function(env)
        env.combat = false
        local host, one, two = hostAndPool(env)
        local anchor = {}

        -- Place the first two cells by index; the third button is not
        -- in the cells and must end up hidden.
        assert_eq(env.secure.Place(
            { { bag = 0, slot = 1 }, { bag = 0, slot = 2 } },
            anchor, function(index) return index * 10, index * 2 end),
            true, "the Place succeeds")

        local points = env.calls("SetPoint")
        assert_eq(#points, 2, "two SetPoint calls")
        assert_eq(points[1].frame, one, "cell 1 anchors button 1")
        assert_eq(points[1].args[1], "TOPLEFT", "the point kind is TOPLEFT")
        assert_eq(points[1].args[2], anchor, "the anchor frame is used")
        assert_eq(points[1].args[3], "TOPLEFT", "the anchor point is TOPLEFT")
        assert_eq(points[1].args[4], 10, "x of index 1")
        assert_eq(points[1].args[5], 2, "y of index 1")
        assert_eq(points[2].frame, two, "cell 2 anchors button 2")
        assert_eq(points[2].args[4], 20, "x of index 2")
        assert_eq(points[2].args[5], 4, "y of index 2")

        -- Buttons show in cell order, then the host shows.
        local shows = env.calls("Show")
        assert_eq(#shows, 3, "two button Shows and one host Show")
        assert_eq(shows[1].frame, one, "button 1 shows")
        assert_eq(shows[2].frame, two, "button 2 shows")
        assert_eq(shows[3].frame, host, "the host shows")
        assert_eq(env.secure.HostShown(), true, "HostShown after Place")

        env.clear()
        assert_eq(env.secure.Place({ { bag = 0, slot = 1 } }, anchor,
            function() return 1, 1 end), true, "the second Place succeeds")

        -- Exactly one Hide record, on the dropped button: the host is
        -- shown again, never hidden.
        local hides = env.calls("Hide")
        assert_eq(#hides, 1, "exactly one Hide call")
        assert_eq(hides[1].frame, two, "the dropped button hides")

        -- Button 1 is re-anchored at its new index and shown again.
        local repoints = env.calls("SetPoint")
        assert_eq(#repoints, 1, "one re-anchor")
        assert_eq(repoints[1].frame, one, "button 1 is re-anchored")
        assert_eq(repoints[1].args[4], 1, "new x")
        assert_eq(repoints[1].args[5], 1, "new y")
        local reshows = env.calls("Show")
        assert_eq(reshows[1].frame, one, "button 1 shows again")
        assert_eq(reshows[2].frame, host, "the host shows again")
    end)
end

return tests
