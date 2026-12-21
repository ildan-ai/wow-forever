local ns = ...

-- Session.lua holds the in-memory "This session" counts, never saved. It is
-- loaded into a fresh namespace for every test so no state can leak between
-- them. Data.lua defines SESSION_IDLE_SECONDS first, since Ended reads it.
local function freshSession()
    local fish = {}
    local dataChunk = loadfile("MehloFishing/Data.lua")
    assert(dataChunk, "cannot load MehloFishing/Data.lua")
    dataChunk("MehloFishing", fish)
    assert(type(fish.Data) == "table", "Data.lua did not define ns.Data")

    local sessionChunk = loadfile("MehloFishing/Session.lua")
    assert(sessionChunk, "cannot load MehloFishing/Session.lua")
    sessionChunk("MehloFishing", fish)
    assert(type(fish.Session) == "table", "Session.lua did not define ns.Session")
    return fish.Session, fish.Data.SESSION_IDLE_SECONDS
end

return {
    -- The window starts empty: nothing has opened a session yet, so there is
    -- no snapshot and no end report at all.
    nil_snapshot_before_anything = function(_, assert_eq)
        local Session = freshSession()
        assert_eq(Session.Snapshot(nil, nil), nil)
        assert_eq(Session.Ended(nil, nil), false)
    end,

    -- A catch with no pole on opens the session quietly: no pole marked as
    -- known, the catch already counted, and the first catch reports true.
    add_without_pole_on_starts_a_session_with_pole_on_known_false = function(_, assert_eq)
        local Session = freshSession()
        local first = Session.Add("Elwynn Forest", 6291, 3, 100)
        assert_eq(first, true)
        local snap = Session.Snapshot("Elwynn Forest", 100)
        assert_eq(snap.poleOnKnown, false)
        assert_eq(snap.startedAt, 100)
        assert_eq(snap.fish, 3)
        local later = Session.Add("Elwynn Forest", 6291, 1, 150)
        assert_eq(later, false)
    end,

    -- First catch answers tell a caller when one session per zone begins: the
    -- opening catch is true, every catch after it in the same session is false.
    first_catch_return_values = function(_, assert_eq)
        local Session = freshSession()
        assert_eq(Session.Add("Durotar", 6291, 1, 10), true)
        assert_eq(Session.Add("Durotar", 6291, 1, 20), false)
        assert_eq(Session.Add("Durotar", 6308, 2, 30), false)
    end,

    -- A second pole on inside the same live session changes nothing: the start
    -- stays where it was and the catch from before is still there.
    session_swap_keeps_totals = function(_, assert_eq)
        local Session = freshSession()
        Session.PoleOn("Orgrimmar", 100)
        assert_eq(Session.Add("Orgrimmar", 6291, 4, 150), true)
        -- Pole on again five minutes later in the same zone: same session.
        Session.PoleOn("Orgrimmar", 100 + 300)
        local snap = Session.Snapshot("Orgrimmar", 100 + 300)
        assert_eq(snap.startedAt, 100)
        assert_eq(snap.poleOnKnown, true)
        assert_eq(snap.zone, "Orgrimmar")
        assert_eq(snap.fish, 4)
        assert_eq(#snap.rows, 1)
        assert_eq(snap.rows[1].itemID, 6291)
        assert_eq(snap.rows[1].count, 4)
    end,

    -- Moving to another zone ends the session at once: the snapshot for the
    -- new zone is nil, and the next catch in that zone opens a fresh session
    -- whose rows hold only the new catch.
    session_zone_change_resets = function(_, assert_eq)
        local Session = freshSession()
        assert_eq(Session.Add("Elwynn Forest", 6291, 5, 100), true)
        assert_eq(Session.Snapshot("Stormwind City", 120), nil)
        assert_eq(Session.Add("Stormwind City", 6291, 2, 130), true)
        local snap = Session.Snapshot("Stormwind City", 130)
        assert_eq(snap.startedAt, 130)
        assert_eq(snap.poleOnKnown, false)
        assert_eq(snap.zone, "Stormwind City")
        assert_eq(snap.fish, 2)
        assert_eq(#snap.rows, 1)
        assert_eq(snap.rows[1].itemID, 6291)
        assert_eq(snap.rows[1].count, 2)
    end,

    -- The idle line sits exactly on SESSION_IDLE_SECONDS: at that second the
    -- session still shows, one second more it is gone, and the next pole on
    -- marks the new session as pole opened.
    session_idle_resets = function(_, assert_eq)
        local Session, IDLE = freshSession()
        Session.PoleOn("Thunder Bluff", 1000)
        assert_eq(Session.Add("Thunder Bluff", 6291, 7, 1010), true)
        -- Exactly SESSION_IDLE_SECONDS after the last catch: still shown.
        local atIdle = Session.Snapshot("Thunder Bluff", 1010 + IDLE)
        assert_eq(atIdle.fish, 7)
        -- One second more: ended.
        assert_eq(Session.Snapshot("Thunder Bluff", 1010 + IDLE + 1), nil)
        -- The next pole on opens a new session and says the pole began it.
        Session.PoleOn("Thunder Bluff", 1010 + IDLE + 60)
        local snap = Session.Snapshot("Thunder Bluff", 1010 + IDLE + 60)
        assert_eq(snap.poleOnKnown, true)
        assert_eq(snap.startedAt, 1010 + IDLE + 60)
        assert_eq(snap.fish, 0)
        assert_eq(#snap.rows, 0)
    end,

    -- Rows are ordered by count descending with ties broken by item id
    -- ascending, and fish is the sum of every row's count.
    row_sorting_and_totals = function(_, assert_eq)
        local Session = freshSession()
        assert_eq(Session.Add("Ashenvale", 6291, 12, 900), true)
        assert_eq(Session.Add("Ashenvale", 6303, 12, 910), false)
        assert_eq(Session.Add("Ashenvale", 6308, 3, 920), false)
        local snap = Session.Snapshot("Ashenvale", 920)
        assert_eq(snap.fish, 27)
        -- Equal counts: lower item id comes first.
        assert_eq(snap.rows[1].itemID, 6291)
        assert_eq(snap.rows[1].count, 12)
        assert_eq(snap.rows[2].itemID, 6303)
        assert_eq(snap.rows[2].count, 12)
        assert_eq(snap.rows[3].itemID, 6308)
        assert_eq(snap.rows[3].count, 3)
    end,

    -- The snapshot shares no table with the module state: editing the copy,
    -- its rows or adding a row leaves the real counts untouched.
    snapshot_is_a_copy = function(_, assert_eq)
        local Session = freshSession()
        assert_eq(Session.Add("Silithus", 6291, 2, 100), true)
        local snap = Session.Snapshot("Silithus", 100)
        snap.fish = 999
        snap.rows[1].count = 999
        snap.rows[1].itemID = 1
        snap.rows[#snap.rows + 1] = { itemID = 7, count = 1 }
        local again = Session.Snapshot("Silithus", 100)
        assert_eq(again.fish, 2)
        assert_eq(#again.rows, 1)
        assert_eq(again.rows[1].itemID, 6291)
        assert_eq(again.rows[1].count, 2)
        assert_eq(again.zone, "Silithus")
    end,

    -- A round trip through another zone must not bring back a session that
    -- Ended already reported as over. The old state stays dropped and the
    -- next catch opens a fresh session with only its own fish.
    zone_round_trip_does_not_revive_a_session = function(_, assert_eq)
        local Session = freshSession()
        assert_eq(Session.Add("A", 6291, 1, 100), true)
        -- Moving to B ends the session for good.
        assert_eq(Session.Snapshot("B", 200), nil)
        -- Coming back to A inside the idle window must NOT revive it.
        assert_eq(Session.Snapshot("A", 300), nil)
        -- The next catch opens a fresh session and reports the first catch.
        assert_eq(Session.Add("A", 6291, 1, 310), true)
        local snap = Session.Snapshot("A", 310)
        assert_eq(snap.fish, 1)
    end,

    -- Idle expiry also drops the counts, so the next catch is the only fish
    -- the new session holds.
    idle_expiry_drops_the_counts = function(_, assert_eq)
        local Session, IDLE = freshSession()
        assert_eq(Session.Add("X", 6291, 5, 100), true)
        -- Well past the idle window the session is gone.
        local afterIdle = 100 + IDLE + 101
        assert_eq(Session.Snapshot("X", afterIdle), nil)
        -- The next catch is a fresh session with only the new catch.
        assert_eq(Session.Add("X", 6291, 2, afterIdle), true)
        local snap = Session.Snapshot("X", afterIdle)
        assert_eq(snap.fish, 2)
        assert_eq(#snap.rows, 1)
        assert_eq(snap.rows[1].count, 2)
    end,

    -- Observe reports true only when it actually dropped a session, so the
    -- caller can tell a change from a no-op.
    observe_reports_whether_it_dropped_a_session = function(_, assert_eq)
        local Session = freshSession()
        -- No session yet: nothing to drop.
        assert_eq(Session.Observe("A", 100), false)
        -- A live session: still nothing to drop.
        assert_eq(Session.Add("A", 6291, 1, 100), true)
        assert_eq(Session.Observe("A", 200), false)
        -- Zone change ends it: Observe drops and reports true.
        assert_eq(Session.Observe("B", 300), true)
        -- Already dropped: no session to drop again.
        assert_eq(Session.Observe("B", 400), false)
    end,

    -- Every bad argument is rejected whole: no session opens, no count moves,
    -- and every valid call afterwards behaves as if the bad ones never came.
    each_bad_argument_rejected_without_changing_state = function(_, assert_eq)
        local Session = freshSession()
        -- With no session yet, a bad call must leave the module empty.
        assert_eq(Session.Add("", 6291, 1, 100), false)
        assert_eq(Session.Add("Z", "", 1, 100), false)
        assert_eq(Session.Add("Z", 6291, "", 100), false)
        assert_eq(Session.Add("Z", 6291, 1, "x"), false)
        assert_eq(Session.Snapshot(nil, nil), nil)
        -- A good call opens the session; a bad one cannot reopen it later.
        assert_eq(Session.Add("Z", 6291, 1, 100), true)
        local snap = Session.Snapshot("Z", 200)
        assert_eq(snap.startedAt, 100)
        assert_eq(snap.fish, 1)
        assert_eq(#snap.rows, 1)
        -- The same bad arguments against a live session change nothing either.
        assert_eq(Session.Add(6291, 6291, 1, 300), false)
        assert_eq(Session.Add("Z", 6291, 0, 300), false)
        assert_eq(Session.Add("Z", 6291, -1, 300), false)
        assert_eq(Session.Add("Z", 6291, 1.5, 300), false)
        assert_eq(Session.Add("Z", 6291.5, 1, 300), false)
        local after = Session.Snapshot("Z", 300)
        assert_eq(after.fish, 1)
        assert_eq(#after.rows, 1)
        assert_eq(after.rows[1].count, 1)
    end,
}