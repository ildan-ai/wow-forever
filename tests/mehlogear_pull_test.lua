-- Tests for the Gear sheet's Pull line: the pull list that travels with
-- a Skills sequence result, the pullLine built from its step names, the
-- SheetModel fields that carry the line and note, and the PullText
-- renderer with the same grey note as the sequence line.
local shared = ...

-- MehloGear loads into its own namespace, never the shared one.
local ns = {}

-- Permissive fake frame: every field (a child like .Inset or a method) is
-- the fake itself, and calling it returns the fake, so frame:Method() and
-- frame.Child:Method() both work.
local fakeFrame
fakeFrame = setmetatable({}, {
    __index = function() return fakeFrame end,
    __call = function() return fakeFrame end,
})

_G.CreateFrame = function() return fakeFrame end
_G.UISpecialFrames = {}
_G.SlashCmdList = {}
_G.UIParent = {}
_G.MehloGearDB = nil

for _, name in ipairs({ "Data.lua", "Weights.lua", "Judge.lua", "Sheet.lua", "UI.lua" }) do
    local chunk = loadfile("MehloGear/" .. name)
    assert(chunk, "cannot load MehloGear/" .. name)
    chunk("MehloGear", ns)
end

local Sheet, UI = ns.Sheet, ns.UI

local tests = {}

-- A talent block with the three warrior trees and the given point spread.
local function talents3(a, b, c)
    return {
        { name = "Arms", points = a },
        { name = "Fury", points = b },
        { name = "Protection", points = c },
    }
end

-- The shared saved Brann record: a level 60 warrior with the given spec
-- chosen (an optional specLevel marks when the talent read was taken).
local function warrior(spec, specLevel)
    return {
        name = "Brann", class = "WARRIOR", level = 60,
        spec = spec, specLevel = specLevel,
        talents = talents3(31, 5, 0),
    }
end

-- The date formatter the tests hand in: it echoes both arguments so the
-- format string and the stamp show up in the footer verbatim.
local function dateFn(fmt, ts)
    return fmt .. "@" .. ts
end

-- A fake Skills query function: it captures the query it was asked and
-- returns the given result (or calls error() when result is a function).
local function queryFn(result)
    local state = { query = nil }
    local fn
    if type(result) == "function" then
        fn = result
    else
        fn = function(query)
            state.query = query
            return result
        end
    end
    return fn, state
end

-- A sequence result like the Rend one, plus an optional pull list.
local function result(pull)
    return {
        schema = 1, basics = false, checked = false,
        single = { { name = "Rend", note = "keep up" }, { name = "Mortal Strike" } },
        pull = pull,
    }
end

-- 1. A valid pull list becomes a "Pull: " line of the step names while
-- the sequence line and note stay exactly as before.
function tests.PullLineShowsTheSourcedSteps(_, assert_eq)
    local fn = queryFn(result({
        { name = "Rockbiter Weapon" },
        { name = "Lightning Bolt", spell = 403 },
    }))
    local view = Sheet.SequenceView(warrior(1), { fn = fn })
    assert_eq(view.state, "ok", "the view's state")
    assert_eq(view.pullLine, "Pull: Rockbiter Weapon, Lightning Bolt",
        "the pull line")
    assert_eq(view.line, "Sequence: 1 Rend (keep up)  2 Mortal Strike",
        "the sequence line is unchanged")
    assert_eq(view.note, "not yet checked in game", "the unchecked note")
end

-- 2. A result without a pull field, or with a pull that is not a usable
-- list, still shows the sequence but no pull line.
function tests.GearAcceptsAResultWithoutThePullField(_, assert_eq)
    local fn = queryFn(result(nil))
    local view = Sheet.SequenceView(warrior(1), { fn = fn })
    assert_eq(view.state, "ok", "no pull field is still ok")
    assert_eq(view.pullLine, nil, "no pull line without a pull field")
    assert_eq(view.line, "Sequence: 1 Rend (keep up)  2 Mortal Strike",
        "the sequence line is unchanged")
    fn = queryFn(result("junk"))
    view = Sheet.SequenceView(warrior(1), { fn = fn })
    assert_eq(view.pullLine, nil, "a string pull is not a list")
    fn = queryFn(result({}))
    view = Sheet.SequenceView(warrior(1), { fn = fn })
    assert_eq(view.pullLine, nil, "an empty pull list has no line")
end

-- 3. Pull entries only count when they are tables with a non-empty
-- string name, and the line caps at three names with an ellipsis.
function tests.PullLineSkipsBadEntriesAndCapsAtThree(_, assert_eq)
    local fn = queryFn(result({ "x", { name = "" }, { name = 5 },
        { name = "A" }, { name = "B" }, { name = "C" }, { name = "D" } }))
    local view = Sheet.SequenceView(warrior(1), { fn = fn })
    assert_eq(view.pullLine, "Pull: A, B, C, ...",
        "bad entries are skipped and the line caps at three")
    fn = queryFn(result({ { name = "A" }, { name = "B" }, { name = "C" } }))
    view = Sheet.SequenceView(warrior(1), { fn = fn })
    assert_eq(view.pullLine, "Pull: A, B, C",
        "exactly three names need no ellipsis")
    fn = queryFn(result({ "x", { name = "" } }))
    view = Sheet.SequenceView(warrior(1), { fn = fn })
    assert_eq(view.pullLine, nil, "no valid name means no pull line")
end

-- 4. Unknown schemas and failed queries hide the view with no pull line,
-- and a missing query function is absent with the enable hint.
function tests.PullIsHiddenOnUnknownSchemaAndFailures(_, assert_eq)
    local bad = result({ { name = "Rockbiter Weapon" } })
    bad.schema = 2
    local fn = queryFn(bad)
    local view = Sheet.SequenceView(warrior(1), { fn = fn })
    assert_eq(view.state, "hidden", "an unknown schema hides the view")
    assert_eq(view.pullLine, nil, "no pull line on an unknown schema")
    fn = queryFn(nil)
    view = Sheet.SequenceView(warrior(1), { fn = fn })
    assert_eq(view.state, "hidden", "a nil result hides the view")
    assert_eq(view.pullLine, nil, "no pull line on a failed query")
    view = Sheet.SequenceView(warrior(1), {})
    assert_eq(view.state, "absent", "the empty env is absent")
    assert_eq(view.pullLine, nil, "no pull line when absent")
    assert_eq(view.hint, "Enable Mehlo Skills for pull and sequence",
        "the empty env's hint")
end

-- 5. The pull note follows the checked flag exactly like the sequence
-- note: it disappears once the result is checked in game.
function tests.PullNoteFollowsTheCheckedFlag(_, assert_eq)
    local checked = result({ { name = "Rockbiter Weapon" } })
    checked.checked = true
    local fn = queryFn(checked)
    local view = Sheet.SequenceView(warrior(1), { fn = fn })
    assert_eq(view.note, nil, "no note once checked")
    local m = UI.SheetModel({ guid = "g1", record = warrior(1) },
        false, nil, {}, dateFn, { fn = fn, db = nil })
    assert_eq(m.pullNote, "", "no pull note once checked")
    fn = queryFn(result({ { name = "Rockbiter Weapon" } }))
    view = Sheet.SequenceView(warrior(1), { fn = fn })
    local m = UI.SheetModel({ guid = "g1", record = warrior(1) },
        false, nil, {}, dateFn, { fn = fn, db = nil })
    assert_eq(m.pullNote, "not yet checked in game",
        "the unchecked model's pull note")
end

-- 6. The sheet model carries the pull line and note, and empty strings
-- when there is nothing to show.
function tests.SheetModelCarriesThePullLine(_, assert_eq)
    local entry = { guid = "g1", record = warrior(1) }
    local fn = queryFn(result({ { name = "Rockbiter Weapon" } }))
    local m = UI.SheetModel(entry, false, nil, {}, dateFn, { fn = fn, db = nil })
    assert_eq(m.pullLine, "Pull: Rockbiter Weapon", "the model's pull line")
    assert_eq(m.pullNote, "not yet checked in game", "the model's pull note")
    assert_eq(m.sequenceLine, "Sequence: 1 Rend (keep up)  2 Mortal Strike",
        "the sequence line is unchanged")
    m = UI.SheetModel(entry, false, nil, {}, dateFn)
    assert_eq(m.pullLine, "", "no pull line without env")
    assert_eq(m.pullNote, "", "no pull note without env")
    fn = queryFn(result(nil))
    m = UI.SheetModel(entry, false, nil, {}, dateFn, { fn = fn, db = nil })
    assert_eq(m.pullLine, "", "no pull line without a pull field")
end

-- 7. The pull text shows the grey note exactly like the sequence text,
-- and nothing at all when there is no pull line.
function tests.PullTextShowsTheGreyNote(_, assert_eq)
    local grey = "|cff8c8c8c"
    assert_eq(UI.PullText({
        pullLine = "Pull: A",
        pullNote = "not yet checked in game",
    }), "Pull: A  " .. grey .. "(not yet checked in game)|r",
        "the line with the grey note")
    assert_eq(UI.PullText({
        pullLine = "Pull: A",
        pullNote = "",
    }), "Pull: A", "the line alone")
    assert_eq(UI.PullText({
        pullLine = "",
        pullNote = "x",
    }), "", "no hint is ever shown on the pull line")
    assert_eq(UI.PullText({}), "", "an empty model")
    assert_eq(UI.PullText(nil), "", "no model at all")
end

return tests
