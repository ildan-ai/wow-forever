-- The layout helpers of Tabs.lua, checked against exact numbers: capacity in
-- whole rows, the column records of each kind with their offsets, widths and
-- justification, and the safe answers when width or height is not a number.
-- Tabs.lua loads into a fresh namespace for every test so no state leaks
-- between them.

local function freshTabs()
    local ns = {}
    local chunk = loadfile("MehloFishing/Tabs.lua")
    assert(chunk, "cannot load MehloFishing/Tabs.lua")
    chunk("MehloFishing", ns)
    assert(type(ns.Tabs) == "table", "Tabs.lua did not define ns.Tabs")
    return ns
end

return {
    -- The fixed shape constants the window draws by: tab names, one row of 16
    -- pixels, the header band and the grip strip at the bottom.
    tabs_shape_constants = function(_, assert_eq)
        local fresh = freshTabs()
        assert_eq(#fresh.Tabs.NAMES, 2)
        assert_eq(fresh.Tabs.NAMES[1], "This session")
        assert_eq(fresh.Tabs.NAMES[2], "Lifetime")
        assert_eq(fresh.Tabs.ROW_HEIGHT, 16)
        assert_eq(fresh.Tabs.BODY_TOP, 206)
        assert_eq(fresh.Tabs.BODY_BOTTOM, 30)
    end,

    -- Capacity counts whole rows between the bands, never negative. A frame
    -- tall enough gives rows down to the pixel; one too short gives none.
    tabs_capacity_rows_and_short_frames = function(_, assert_eq)
        local fresh = freshTabs()
        -- 206 + 30 leaves 176 of body room, which is 11 full rows.
        assert_eq(fresh.Tabs.Capacity(236), 0)
        assert_eq(fresh.Tabs.Capacity(412), 11)
        -- Half a row fits nowhere: the floor drops it.
        assert_eq(fresh.Tabs.Capacity(419), 11)
        assert_eq(fresh.Tabs.Capacity(428), 12)
        -- Below the bands the body has nothing left, but capacity stays 0
        -- rather than a negative number.
        assert_eq(fresh.Tabs.Capacity(206), 0)
        assert_eq(fresh.Tabs.Capacity(100), 0)
    end,

    -- Capacity on bad input answers 0 instead of throwing, because a half
    -- built window must not break the draw.
    tabs_capacity_bad_input = function(_, assert_eq)
        local fresh = freshTabs()
        assert_eq(fresh.Tabs.Capacity(nil), 0)
        assert_eq(fresh.Tabs.Capacity("x"), 0)
        assert_eq(fresh.Tabs.Capacity(true), 0)
        assert_eq(fresh.Tabs.Capacity({}), 0)
    end,

    -- The session columns at the default width of 360: name left justified
    -- beside caught (60) and worth (90), both right justified, all inside a
    -- 16 pixel margin on each side.
    tabs_columns_session_width_360 = function(_, assert_eq)
        local fresh = freshTabs()
        local cols = fresh.Tabs.Columns(360, "session")
        assert_eq(#cols, 3)
        -- Name: from the left margin up to where caught starts.
        assert_eq(cols[1].x, 16)
        assert_eq(cols[1].w, 178)
        assert_eq(cols[1].justify, "LEFT")
        -- Caught: fixed 60 wide, right justified, ending where worth begins.
        assert_eq(cols[2].x, 194)
        assert_eq(cols[2].w, 60)
        assert_eq(cols[2].justify, "RIGHT")
        -- Worth: fixed 90 wide, right justified, its right edge on the margin.
        assert_eq(cols[3].x, 254)
        assert_eq(cols[3].w, 90)
        assert_eq(cols[3].justify, "RIGHT")
    end,

    -- The lifetime columns carry four entries with last, worth and caught
    -- placed right to left; the last column ends exactly 16 before the right
    -- edge and the name fills what remains.
    tabs_columns_lifetime_last_at_right_edge = function(_, assert_eq)
        local fresh = freshTabs()
        local w = 400
        local cols = fresh.Tabs.Columns(w, "lifetime")
        assert_eq(#cols, 4)
        assert_eq(cols[1].justify, "LEFT")
        assert_eq(cols[2].justify, "RIGHT")
        assert_eq(cols[3].justify, "RIGHT")
        assert_eq(cols[4].justify, "RIGHT")
        -- Widths of the fixed columns from right to left: 70, 80, 50.
        assert_eq(cols[4].w, 70)
        assert_eq(cols[3].w, 80)
        assert_eq(cols[2].w, 50)
        -- The last column's right edge sits on the margin line.
        assert_eq(cols[4].x + cols[4].w, w - 16)
        -- Each fixed column butts against its neighbour to its right.
        assert_eq(cols[3].x + cols[3].w, cols[4].x)
        assert_eq(cols[2].x + cols[2].w, cols[3].x)
    end,

    -- Zones lists three columns: zone left justified, fish and sessions right
    -- justified with fixed widths.
    tabs_columns_zones_three_columns = function(_, assert_eq)
        local fresh = freshTabs()
        local cols = fresh.Tabs.Columns(360, "zones")
        assert_eq(#cols, 3)
        assert_eq(cols[1].justify, "LEFT")
        assert_eq(cols[2].justify, "RIGHT")
        assert_eq(cols[3].justify, "RIGHT")
        assert_eq(cols[2].w, 60)
        assert_eq(cols[3].w, 90)
        assert_eq(cols[3].x + cols[3].w, 344)
    end,

    -- A width that is not a number falls back to 360, so a caller with no
    -- measured size yet still gets the same line up as the default.
    tabs_columns_non_number_width_falls_back_to_360 = function(_, assert_eq)
        local fresh = freshTabs()
        local nilWidth = fresh.Tabs.Columns(nil, "session")
        local textWidth = fresh.Tabs.Columns("wide", "session")
        local numberCols = fresh.Tabs.Columns(360, "session")
        assert_eq(#nilWidth, #numberCols)
        assert_eq(nilWidth[1].x, numberCols[1].x)
        assert_eq(nilWidth[3].w, numberCols[3].w)
        assert_eq(textWidth[1].w, numberCols[1].w)
        assert_eq(textWidth[3].x, numberCols[3].x)
    end,

    -- An unknown kind lays out like the session columns, so a stale saved
    -- kind cannot leave the header without any columns.
    tabs_columns_unknown_kind_uses_session = function(_, assert_eq)
        local fresh = freshTabs()
        local weird = fresh.Tabs.Columns(360, "bogus")
        local session = fresh.Tabs.Columns(360, "session")
        assert_eq(#weird, #session)
        for i = 1, #session do
            assert_eq(weird[i].x, session[i].x)
            assert_eq(weird[i].w, session[i].w)
            assert_eq(weird[i].justify, session[i].justify)
        end
    end,

    -- A list that fits in the room comes back untouched: the very same table
    -- and no truncation note.
    tabs_fit_all_items_returns_same_table_and_nil = function(_, assert_eq)
        local fresh = freshTabs()
        local items = { "a", "b", "c" }
        local shown, note = fresh.Tabs.Fit(items, 4, "fish")
        assert_eq(shown, items)
        assert_eq(note, nil)
        assert_eq(#shown, 3)
        assert_eq(shown[2], "b")
    end,

    -- One too many: only room - 1 items are shown so one line is left for
    -- the note, which counts everything hidden. Five items in four lines show
    -- three with "+2 more fish."
    tabs_fit_one_too_many_shows_room_minus_one_with_note = function(_, assert_eq)
        local fresh = freshTabs()
        local items = { "a", "b", "c", "d", "e" }
        local shown, note = fresh.Tabs.Fit(items, 4, "fish")
        assert_eq(#shown, 3)
        assert_eq(shown[1], "a")
        assert_eq(shown[3], "c")
        assert_eq(note, "+2 more fish. Make the window taller.")
    end,

    -- No room at all hides everything but still reports every item as hidden;
    -- whether the caller has a line for the note is its own decision.
    tabs_fit_zero_room_shows_nothing_but_counts_all = function(_, assert_eq)
        local fresh = freshTabs()
        local items = { "a", "b", "c", "d", "e" }
        local shown, note = fresh.Tabs.Fit(items, 0, "fish")
        assert_eq(#shown, 0)
        assert_eq(note, "+5 more fish. Make the window taller.")
    end,

    -- Bad input never throws: anything that is not a table counts as an empty
    -- list and anything that is not a number counts as no room.
    tabs_fit_bad_input_does_not_throw = function(_, assert_eq)
        local fresh = freshTabs()
        local shown, note = fresh.Tabs.Fit(nil, 4, "fish")
        assert_eq(#shown, 0)
        assert_eq(note, nil)
        shown, note = fresh.Tabs.Fit("nope", "wide", "fish")
        assert_eq(#shown, 0)
        assert_eq(note, nil)
        shown, note = fresh.Tabs.Fit({ "a", "b" }, true, "fish")
        assert_eq(#shown, 0)
        assert_eq(note, "+2 more fish. Make the window taller.")
        shown, note = fresh.Tabs.Fit({ "a", "b" }, 2, 7)
        assert_eq(#shown, 2)
        assert_eq(note, nil)
    end,
}