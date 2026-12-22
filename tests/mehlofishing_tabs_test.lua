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
        assert_eq(fresh.Tabs.BODY_TOP, 224)
        assert_eq(fresh.Tabs.BODY_BOTTOM, 30)
    end,

    -- The extra offset starts at zero: the tabs sit at their base position
    -- until an open picker list pushes them down.
    tabs_extra_starts_at_zero = function(_, assert_eq)
        local fresh = freshTabs()
        assert_eq(fresh.Tabs.extra, 0)
    end,

    -- Capacity counts whole rows between the bands, never negative. A frame
    -- tall enough gives rows down to the pixel; one too short gives none.
    tabs_capacity_rows_and_short_frames = function(_, assert_eq)
        local fresh = freshTabs()
        -- 224 + 30: a 478 frame leaves 224 of body room, which is 14 full rows.
        assert_eq(fresh.Tabs.Capacity(254), 0)
        assert_eq(fresh.Tabs.Capacity(478), 14)
        -- Half a row fits nowhere: the floor drops it.
        assert_eq(fresh.Tabs.Capacity(477), 13)
        -- Below the bands the body has nothing left, but capacity stays 0
        -- rather than a negative number.
        assert_eq(fresh.Tabs.Capacity(224), 0)
        assert_eq(fresh.Tabs.Capacity(100), 0)
    end,

    -- Capacity shrinks by whole rows when the open list pushes the band down:
    -- the extra pixels leave the body room before the grip strip is measured.
    tabs_capacity_shrinks_with_extra = function(_, assert_eq)
        local fresh = freshTabs()
        assert_eq(fresh.Tabs.Capacity(478), 14)
        fresh.Tabs.extra = 44
        assert_eq(fresh.Tabs.Capacity(478), 11)
        fresh.Tabs.extra = 0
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

    -- SessionLines: nosession state gives header note + body note, nothing else.
    session_lines_nosession = function(_, assert_eq)
        local fresh = freshTabs()
        local model = {
            state = "nosession",
            header = "No session yet.",
            note = "Put the pole on.",
            worthNote = nil,
            rows = {},
            total = { count = 0, worth = "" },
        }
        local lines = fresh.Tabs.SessionLines(model, 10)
        -- Header line + note line, two lines total.
        assert_eq(#lines, 2)
        assert_eq(lines[1].kind, "note")
        assert_eq(lines[1].cols[1], "No session yet.")
        assert_eq(lines[2].kind, "note")
        assert_eq(lines[2].cols[1], "Put the pole on.")
    end,

    -- SessionLines: empty state gives header note (if any) + body note only.
    session_lines_empty = function(_, assert_eq)
        local fresh = freshTabs()
        local model = {
            state = "empty",
            header = "Started at 5 PM.",
            note = "No fish caught yet.",
            worthNote = nil,
            rows = {},
            total = { count = 0, worth = "" },
        }
        local lines = fresh.Tabs.SessionLines(model, 10)
        assert_eq(#lines, 2)
        assert_eq(lines[1].kind, "note")
        assert_eq(lines[1].cols[1], "Started at 5 PM.")
        assert_eq(lines[2].kind, "note")
        assert_eq(lines[2].cols[1], "No fish caught yet.")
    end,

    -- SessionLines: rows state gives note, head, row(s), more, total, note in order.
    session_lines_rows_state_order_and_content = function(_, assert_eq)
        local fresh = freshTabs()
        local model = {
            state = "rows",
            header = "Since 3 PM (42 min)",
            note = nil,
            worthNote = "last Market price, today",
            rows = {
                { itemID = 1, name = "Cod", count = 3, worth = "1g" },
                { itemID = 2, name = "Trout", count = 2, worth = "2g" },
            },
            total = { count = 5, worth = "3g" },
        }
        local lines = fresh.Tabs.SessionLines(model, 10)
        -- note(header), head, row, row, total, note(worthNote) = 6 lines.
        assert_eq(#lines, 6)
        assert_eq(lines[1].kind, "note")
        assert_eq(lines[1].cols[1], "Since 3 PM (42 min)")
        assert_eq(lines[2].kind, "head")
        assert_eq(lines[2].cols[1], "Fish")
        assert_eq(lines[2].cols[2], "Caught")
        assert_eq(lines[2].cols[3], "Worth now")
        assert_eq(lines[3].kind, "row")
        assert_eq(lines[3].cols[1], "Cod")
        assert_eq(lines[3].cols[2], "3")
        assert_eq(lines[3].cols[3], "1g")
        assert_eq(lines[3].itemID, 1)
        assert_eq(lines[4].kind, "row")
        assert_eq(lines[4].cols[1], "Trout")
        assert_eq(lines[4].cols[2], "2")
        assert_eq(lines[4].cols[3], "2g")
        assert_eq(lines[4].itemID, 2)
        assert_eq(lines[5].kind, "total")
        assert_eq(lines[5].cols[1], "Total")
        assert_eq(lines[5].cols[2], "5")
        assert_eq(lines[5].cols[3], "3g")
        assert_eq(lines[6].kind, "note")
        assert_eq(lines[6].cols[1], "last Market price, today")
    end,

    -- SessionLines: capacity that fits only 2 of 5 rows shows 1 row and a "+4 more" line.
    -- capacity = fixed(4) + 2; room for rows = 2, Fit shows 1 + more line.
    session_lines_capacity_fits_one_row_shows_more = function(_, assert_eq)
        local fresh = freshTabs()
        local model = {
            state = "rows",
            header = "Since 3 PM",
            note = nil,
            worthNote = "prices here",
            rows = {
                { itemID = 1, name = "A", count = 1, worth = "1g" },
                { itemID = 2, name = "B", count = 1, worth = "1g" },
                { itemID = 3, name = "C", count = 1, worth = "1g" },
                { itemID = 4, name = "D", count = 1, worth = "1g" },
                { itemID = 5, name = "E", count = 1, worth = "1g" },
            },
            total = { count = 5, worth = "5g" },
        }
        -- fixed = 1(header) + 1(head) + 1(total) + 1(worthNote) = 4.
        -- capacity = fixed + 2 = 6, so room = 6 - 4 = 2.
        -- Tabs.Fit with 5 items in 2 rooms: shown = 1, more = "+4 more fish. Make the window taller."
        local lines = fresh.Tabs.SessionLines(model, 6)
        -- Lines: header note, head, 1 row, more, total, worthNote = 6 lines.
        assert_eq(#lines, 6)
        assert_eq(lines[1].kind, "note")  -- header
        assert_eq(lines[2].kind, "head")
        assert_eq(lines[3].kind, "row")   -- 1 row shown
        assert_eq(lines[3].cols[1], "A")
        assert_eq(lines[4].kind, "more")
        assert_eq(lines[4].cols[1], "+4 more fish. Make the window taller.")
        assert_eq(lines[5].kind, "total")
        assert_eq(lines[6].kind, "note")  -- worthNote
    end,

    -- SessionLines: capacity 0 returns {}; nil model returns {}.
    session_lines_bad_input_gives_empty = function(_, assert_eq)
        local fresh = freshTabs()
        assert_eq(#fresh.Tabs.SessionLines(nil, 10), 0)
        assert_eq(#fresh.Tabs.SessionLines({ state = "rows" }, 0), 0)
        assert_eq(#fresh.Tabs.SessionLines("nope", 5), 0)
        assert_eq(#fresh.Tabs.SessionLines({}, "x"), 0)
        assert_eq(#fresh.Tabs.SessionLines({ state = "nosession" }, -1), 0)
    end,

    -- SessionLines: result never exceeds capacity.
    session_lines_result_never_exceeds_capacity = function(_, assert_eq)
        local fresh = freshTabs()
        local model = {
            state = "rows",
            header = "header text",
            note = nil,
            worthNote = "some note",
            rows = {
                { itemID = 1, name = "X", count = 1, worth = "?" },
                { itemID = 2, name = "Y", count = 1, worth = "?" },
                { itemID = 3, name = "Z", count = 1, worth = "?" },
            },
            total = { count = 3, worth = "?" },
        }
        -- All 7 lines would fit in 8, but ask for 3 to force truncation.
        local lines = fresh.Tabs.SessionLines(model, 3)
        assert_eq(#lines <= 3, true)
    end,

    -- SessionLines cuts from the end and keeps the first capacity lines: with
    -- header + worthNote + 3 rows and capacity 3 the kept kinds are note, head,
    -- then the first row line; the first line's first column is still the header.
    session_lines_cut_keeps_first_lines = function(_, assert_eq)
        local fresh = freshTabs()
        local model = {
            state = "rows",
            header = "header text",
            note = nil,
            worthNote = "worth note",
            rows = {
                { itemID = 1, name = "A", count = 1, worth = "1g" },
                { itemID = 2, name = "B", count = 1, worth = "2g" },
                { itemID = 3, name = "C", count = 1, worth = "3g" },
            },
            total = { count = 3, worth = "6g" },
        }
        local lines = fresh.Tabs.SessionLines(model, 3)
        -- raw lines are note, head, more, total, note; cut to 3 keeps the header note, the column head and the more line
        assert_eq(#lines, 3)
        assert_eq(lines[1].kind, "note")
        assert_eq(lines[1].cols[1], "header text")
        assert_eq(lines[2].kind, "head")
        assert_eq(lines[2].cols[1], "Fish")
        assert_eq(lines[3].kind, "more")
        assert_eq(lines[3].cols[1], "+3 more fish. Make the window taller.")
    end,

    -- LifetimeLines: nocatches state gives header and note only.
    lifetime_lines_nocatches = function(_, assert_eq)
        local fresh = freshTabs()
        local model = {
            state = "nocatches",
            header = "Mehlo, counted since Dec 1.",
            note = "No catches saved yet. Fish with the pole on and they are counted here.",
            worthNote = nil,
            rows = {},
            total = { count = 0, worth = "" },
            zones = {},
        }
        local lines = fresh.Tabs.LifetimeLines(model, 10)
        assert_eq(#lines, 2)
        assert_eq(lines[1].kind, "note")
        assert_eq(lines[1].cols[1], "Mehlo, counted since Dec 1.")
        assert_eq(lines[2].kind, "note")
        assert_eq(lines[2].cols[1], "No catches saved yet. Fish with the pole on and they are counted here.")
    end,

    -- LifetimeLines: rows state with two zones and ample capacity gives the
    -- full layout in order with the right columns.
    lifetime_lines_rows_with_zones_full_layout = function(_, assert_eq)
        local fresh = freshTabs()
        local model = {
            state = "rows",
            header = "Mehlo, counted since Dec 1.",
            note = "Not recorded before Dec 1.",
            worthNote = "last Market price, today",
            rows = {
                { itemID = 1, name = "Cod", count = 3, worth = "1g", last = "today" },
                { itemID = 2, name = "Trout", count = 2, worth = "2g", last = "yesterday" },
            },
            total = { count = 5, worth = "3g" },
            zones = {
                { zone = "Elwynn", fish = 3, sessions = "2" },
                { zone = "Durotar", fish = 2, sessions = "not recorded" },
            },
        }
        -- Capacity large enough for every line including the zone block.
        local lines = fresh.Tabs.LifetimeLines(model, 15)
        -- Expected kinds: note(header), note(note), head, row, row, total, note(worthNote), zonehead, zone, zone
        assert_eq(#lines, 10)
        -- Header note
        assert_eq(lines[1].kind, "note")
        assert_eq(lines[1].cols[1], "Mehlo, counted since Dec 1.")
        -- Body note
        assert_eq(lines[2].kind, "note")
        assert_eq(lines[2].cols[1], "Not recorded before Dec 1.")
        -- Column head for fish
        assert_eq(lines[3].kind, "head")
        assert_eq(lines[3].cols[1], "Fish")
        assert_eq(lines[3].cols[2], "Caught")
        assert_eq(lines[3].cols[3], "Worth now")
        assert_eq(lines[3].cols[4], "Last")
        -- Row 1
        assert_eq(lines[4].kind, "row")
        assert_eq(lines[4].cols[1], "Cod")
        assert_eq(lines[4].cols[2], "3")
        assert_eq(lines[4].cols[3], "1g")
        assert_eq(lines[4].cols[4], "today")
        assert_eq(lines[4].itemID, 1)
        -- Row 2
        assert_eq(lines[5].kind, "row")
        assert_eq(lines[5].cols[1], "Trout")
        assert_eq(lines[5].cols[2], "2")
        assert_eq(lines[5].cols[3], "2g")
        assert_eq(lines[5].cols[4], "yesterday")
        assert_eq(lines[5].itemID, 2)
        -- Total
        assert_eq(lines[6].kind, "total")
        assert_eq(lines[6].cols[1], "Total")
        assert_eq(lines[6].cols[2], "5")
        assert_eq(lines[6].cols[3], "3g")
        assert_eq(lines[6].cols[4], "")
        -- Worth note
        assert_eq(lines[7].kind, "note")
        assert_eq(lines[7].cols[1], "last Market price, today")
        -- Zone head
        assert_eq(lines[8].kind, "zonehead")
        assert_eq(lines[8].cols[1], "Zone")
        assert_eq(lines[8].cols[2], "Fish")
        assert_eq(lines[8].cols[3], "Sessions")
        -- Zone 1
        assert_eq(lines[9].kind, "zone")
        assert_eq(lines[9].cols[1], "Elwynn")
        assert_eq(lines[9].cols[2], "3")
        assert_eq(lines[9].cols[3], "2")
        -- Zone 2
        assert_eq(lines[10].kind, "zone")
        assert_eq(lines[10].cols[1], "Durotar")
        assert_eq(lines[10].cols[2], "2")
        assert_eq(lines[10].cols[3], "not recorded")
    end,

    -- LifetimeLines: small capacity keeps the zone reserve and shows a fish
    -- more line; the zone head still appears when there's room left.
    lifetime_lines_small_capacity_keeps_zone_reserve_shows_more = function(_, assert_eq)
        local fresh = freshTabs()
        local model = {
            state = "rows",
            header = "H",
            note = "N",
            worthNote = "W",
            rows = {
                { itemID = 1, name = "A", count = 1, worth = "1g", last = "?" },
                { itemID = 2, name = "B", count = 1, worth = "1g", last = "?" },
                { itemID = 3, name = "C", count = 1, worth = "1g", last = "?" },
                { itemID = 4, name = "D", count = 1, worth = "1g", last = "?" },
                { itemID = 5, name = "E", count = 1, worth = "1g", last = "?" },
            },
            total = { count = 5, worth = "5g" },
            zones = {
                { zone = "Z1", fish = 3, sessions = "2" },
            },
        }
        -- fixed = notesSoFar(2) + 1(head) + 1(total) + 1(worthNote) = 5.
        -- zoneReserve = min(1+1, 4) = 2.
        -- fishRoom = 9 - 5 - 2 = 2. Fit with 5 items in 2 rooms: shown = 1, more = "+4 more".
        -- Lines so far: note(header), note(note), head, row, more, total, note(worthNote) = 7.
        -- left = 9 - 7 = 2 ≥ 2, so draw zonehead and one zone.
        local lines = fresh.Tabs.LifetimeLines(model, 9)
        assert_eq(#lines <= 9, true)
        -- Should contain the more line showing hidden fish.
        local foundMore = false
        for _, line in ipairs(lines) do
            if line.kind == "more" then
                foundMore = true
            end
        end
        assert_eq(foundMore, true)
        -- The zone head must be present because we reserved space.
        local foundZoneHead = false
        for _, line in ipairs(lines) do
            if line.kind == "zonehead" then
                foundZoneHead = true
            end
        end
        assert_eq(foundZoneHead, true)
    end,

    -- LifetimeLines: capacity 0 and nil model give {}.
    lifetime_lines_bad_input_gives_empty = function(_, assert_eq)
        local fresh = freshTabs()
        assert_eq(#fresh.Tabs.LifetimeLines(nil, 10), 0)
        assert_eq(#fresh.Tabs.LifetimeLines({ state = "rows" }, 0), 0)
        assert_eq(#fresh.Tabs.LifetimeLines("nope", 5), 0)
        assert_eq(#fresh.Tabs.LifetimeLines({}, "x"), 0)
        assert_eq(#fresh.Tabs.LifetimeLines({ state = "nocatches" }, -1), 0)
    end,

    -- LifetimeLines: result never exceeds capacity even with many lines.
    lifetime_lines_result_never_exceeds_capacity = function(_, assert_eq)
        local fresh = freshTabs()
        local model = {
            state = "rows",
            header = "header text",
            note = "some note",
            worthNote = "worth note",
            rows = {
                { itemID = 1, name = "X", count = 1, worth = "?", last = "?" },
                { itemID = 2, name = "Y", count = 1, worth = "?", last = "?" },
                { itemID = 3, name = "Z", count = 1, worth = "?", last = "?" },
            },
            total = { count = 3, worth = "?" },
            zones = {
                { zone = "A", fish = 1, sessions = "1" },
                { zone = "B", fish = 2, sessions = "2" },
            },
        }
        -- Ask for fewer than needed to force truncation.
        local lines = fresh.Tabs.LifetimeLines(model, 5)
        assert_eq(#lines <= 5, true)
    end,
}